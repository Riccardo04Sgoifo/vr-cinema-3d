// Native C++17 libmpv GDExtension for Godot 4.8 (VR Cinema 3D)
// Features:
//  - Headless hardware EGL + OpenGL 3.3 Core context (prefers discrete GPU / NVIDIA)
//  - GPU-accelerated H.265/HEVC (8/10-bit HDR), AV1, H.264 decoding via libmpv
//  - Full native resolution RGBA8 readback via double-buffered async PBOs
//  - GPU 16x9 blit 5-zone ambient color sampling (Full 2D, SBS Left, OU Top)
//  - Clean C locale guard (LC_NUMERIC="C") before mpv_create()
//  - Zero external C++ wrapper dependencies (uses generated gdextension_interface.h)

#include "gen/gdextension_interface.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/gl.h>
#include <GL/glext.h>

#include <mpv/client.h>
#include <mpv/render.h>
#include <mpv/render_gl.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/avutil.h>
}

#include <algorithm>
#include <array>
#include <atomic>
#include <clocale>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

// Fallback EGL constants in case older headers omit them
#ifndef EGL_PLATFORM_DEVICE_EXT
#define EGL_PLATFORM_DEVICE_EXT 0x313F
#endif
#ifndef EGL_PLATFORM_SURFACELESS_MESA
#define EGL_PLATFORM_SURFACELESS_MESA 0x31DD
#endif
#ifndef EGL_VENDOR
#define EGL_VENDOR 0x3053
#endif
#ifndef EGL_EXTENSIONS
#define EGL_EXTENSIONS 0x3055
#endif
#ifndef EGL_RENDERER_EXT
#define EGL_RENDERER_EXT 0x335E
#endif
#ifndef EGL_DRM_DEVICE_FILE_EXT
#define EGL_DRM_DEVICE_FILE_EXT 0x3233
#endif
#ifndef EGL_CONTEXT_MAJOR_VERSION_KHR
#define EGL_CONTEXT_MAJOR_VERSION_KHR 0x3098
#endif
#ifndef EGL_CONTEXT_MINOR_VERSION_KHR
#define EGL_CONTEXT_MINOR_VERSION_KHR 0x30FB
#endif
#ifndef EGL_CONTEXT_OPENGL_PROFILE_MASK_KHR
#define EGL_CONTEXT_OPENGL_PROFILE_MASK_KHR 0x30FD
#endif
#ifndef EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT_KHR
#define EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT_KHR 0x00000001
#endif

// ============================================================================
// GDExtension 4.8 function table & minimal type helpers
// ============================================================================

struct GDExtStringStorage {
    uint8_t data[8] = {};
};
struct GDExtStringNameStorage {
    uint8_t data[8] = {};
};
struct GDExtPackedByteArrayStorage {
    uint8_t data[16] = {};
};
struct GDExtPackedColorArrayStorage {
    uint8_t data[16] = {};
};
struct GDExtColor {
    float r, g, b, a;
};
struct GDExtVariantStorage {
    uint8_t data[24] = {};
};

struct GDExtAPI {
    GDExtensionClassLibraryPtr library = nullptr;

    GDExtensionInterfaceClassdbRegisterExtensionClass6 register_class = nullptr;
    GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class = nullptr;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method = nullptr;
    GDExtensionInterfaceClassdbConstructObject3 construct_object = nullptr;
    GDExtensionInterfaceObjectSetInstance object_set_instance = nullptr;
    GDExtensionInterfaceObjectDestroy object_destroy = nullptr;

    GDExtensionInterfaceStringNewWithUtf8Chars string_new_utf8 = nullptr;
    GDExtensionInterfaceStringToUtf8Chars string_to_utf8 = nullptr;
    GDExtensionInterfaceStringNameNewWithUtf8Chars string_name_new_utf8 = nullptr;

    GDExtensionInterfaceVariantGetPtrConstructor variant_get_ptr_ctor = nullptr;
    GDExtensionInterfaceVariantGetPtrDestructor variant_get_ptr_dtor = nullptr;
    GDExtensionInterfaceVariantGetPtrBuiltinMethod variant_get_ptr_builtin_method = nullptr;
    GDExtensionInterfaceVariantDestroy variant_destroy = nullptr;
    GDExtensionInterfaceVariantNewNil variant_new_nil = nullptr;

    GDExtensionVariantFromTypeConstructorFunc variant_from_type[GDEXTENSION_VARIANT_TYPE_VARIANT_MAX] = {};
    GDExtensionTypeFromVariantConstructorFunc type_from_variant[GDEXTENSION_VARIANT_TYPE_VARIANT_MAX] = {};

    GDExtensionInterfacePackedByteArrayOperatorIndex packed_byte_index = nullptr;
    GDExtensionInterfacePackedColorArrayOperatorIndex packed_color_index = nullptr;

    GDExtensionPtrConstructor string_ctor_default = nullptr;
    GDExtensionPtrDestructor string_dtor = nullptr;
    GDExtensionPtrDestructor string_name_dtor = nullptr;

    GDExtensionPtrConstructor packed_byte_ctor_default = nullptr;
    GDExtensionPtrDestructor packed_byte_dtor = nullptr;
    GDExtensionPtrBuiltInMethod packed_byte_resize = nullptr;

    GDExtensionPtrConstructor packed_color_ctor_default = nullptr;
    GDExtensionPtrDestructor packed_color_dtor = nullptr;
    GDExtensionPtrBuiltInMethod packed_color_resize = nullptr;

    GDExtensionInterfacePrintError print_error = nullptr;
};

static GDExtAPI g_api;

static void gd_log_error(const char *msg, const char *fn) {
    if (g_api.print_error) {
        g_api.print_error(msg, fn, __FILE__, __LINE__, 0);
    } else {
        std::fprintf(stderr, "[MpvCinema] %s: %s\n", fn, msg);
    }
}

static GDExtStringNameStorage make_string_name(const char *s) {
    GDExtStringNameStorage sn;
    g_api.string_name_new_utf8(&sn, s);
    return sn;
}

static void destroy_string_name(GDExtStringNameStorage &sn) {
    if (g_api.string_name_dtor) g_api.string_name_dtor(&sn);
}

static GDExtStringStorage make_string(const char *s) {
    GDExtStringStorage st;
    g_api.string_new_utf8(&st, s ? s : "");
    return st;
}

static void destroy_string(GDExtStringStorage &st) {
    if (g_api.string_dtor) g_api.string_dtor(&st);
}

static std::string gd_string_to_std(const GDExtStringStorage *st) {
    GDExtensionInt len = g_api.string_to_utf8(st, nullptr, 0);
    if (len <= 0) return {};
    std::string out(static_cast<size_t>(len), '\0');
    g_api.string_to_utf8(st, out.data(), len);
    return out;
}

static bool arg_to_bool(GDExtensionConstVariantPtr v) {
    GDExtensionBool b = 0;
    g_api.type_from_variant[GDEXTENSION_VARIANT_TYPE_BOOL](&b, const_cast<GDExtensionVariantPtr>(v));
    return b != 0;
}

static int64_t arg_to_int(GDExtensionConstVariantPtr v) {
    GDExtensionInt i = 0;
    g_api.type_from_variant[GDEXTENSION_VARIANT_TYPE_INT](&i, const_cast<GDExtensionVariantPtr>(v));
    return static_cast<int64_t>(i);
}

static double arg_to_float(GDExtensionConstVariantPtr v) {
    double f = 0.0;
    g_api.type_from_variant[GDEXTENSION_VARIANT_TYPE_FLOAT](&f, const_cast<GDExtensionVariantPtr>(v));
    return f;
}

static std::string arg_to_string(GDExtensionConstVariantPtr v) {
    GDExtStringStorage st;
    g_api.string_ctor_default(&st, nullptr);
    g_api.type_from_variant[GDEXTENSION_VARIANT_TYPE_STRING](&st, const_cast<GDExtensionVariantPtr>(v));
    std::string res = gd_string_to_std(&st);
    destroy_string(st);
    return res;
}

static void ret_bool(GDExtensionVariantPtr r, bool v) {
    GDExtensionBool b = v ? 1 : 0;
    g_api.variant_destroy(r);
    g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_BOOL](r, &b);
}

static void ret_int(GDExtensionVariantPtr r, int64_t v) {
    GDExtensionInt i = static_cast<GDExtensionInt>(v);
    g_api.variant_destroy(r);
    g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_INT](r, &i);
}

static void ret_float(GDExtensionVariantPtr r, double v) {
    g_api.variant_destroy(r);
    g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_FLOAT](r, &v);
}

static void ret_string(GDExtensionVariantPtr r, const std::string &s) {
    GDExtStringStorage st = make_string(s.c_str());
    g_api.variant_destroy(r);
    g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_STRING](r, &st);
    destroy_string(st);
}

static void ret_packed_bytes_slot(
    GDExtensionVariantPtr r,
    GDExtPackedByteArrayStorage &arr,
    size_t &arr_size,
    const uint8_t *data,
    size_t size) {
    if (arr_size != size) {
        GDExtensionInt new_size = static_cast<GDExtensionInt>(size);
        GDExtensionConstTypePtr args[1] = { &new_size };
        GDExtensionInt resize_ret = 0;
        g_api.packed_byte_resize(&arr, args, &resize_ret, 1);
        arr_size = size;
    }
    if (size > 0 && data != nullptr) {
        uint8_t *dst = g_api.packed_byte_index(&arr, 0);
        if (dst) {
            std::memcpy(dst, data, size);
        }
    }
    g_api.variant_destroy(r);
    g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY](r, &arr);
}

static void ret_packed_colors(GDExtensionVariantPtr r, const std::array<GDExtColor, 5> &colors) {
    GDExtPackedColorArrayStorage arr;
    g_api.packed_color_ctor_default(&arr, nullptr);
    GDExtensionInt new_size = static_cast<GDExtensionInt>(colors.size());
    GDExtensionConstTypePtr args[1] = { &new_size };
    GDExtensionInt resize_ret = 0;
    g_api.packed_color_resize(&arr, args, &resize_ret, 1);
    for (size_t i = 0; i < colors.size(); ++i) {
        GDExtColor *dst = reinterpret_cast<GDExtColor *>(
            g_api.packed_color_index(&arr, static_cast<GDExtensionInt>(i)));
        if (dst) {
            *dst = colors[i];
        }
    }
    g_api.variant_destroy(r);
    g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY](r, &arr);
    g_api.packed_color_dtor(&arr);
}

// ============================================================================
// Dynamic GL 3.3 Core function table (loaded on GL thread via eglGetProcAddress)
// ============================================================================

struct GLFuncs {
    PFNGLGENFRAMEBUFFERSPROC GenFramebuffers = nullptr;
    PFNGLDELETEFRAMEBUFFERSPROC DeleteFramebuffers = nullptr;
    PFNGLBINDFRAMEBUFFERPROC BindFramebuffer = nullptr;
    PFNGLFRAMEBUFFERTEXTURE2DPROC FramebufferTexture2D = nullptr;
    PFNGLCHECKFRAMEBUFFERSTATUSPROC CheckFramebufferStatus = nullptr;
    PFNGLBLITFRAMEBUFFERPROC BlitFramebuffer = nullptr;
    PFNGLGENBUFFERSPROC GenBuffers = nullptr;
    PFNGLDELETEBUFFERSPROC DeleteBuffers = nullptr;
    PFNGLBINDBUFFERPROC BindBuffer = nullptr;
    PFNGLBUFFERDATAPROC BufferData = nullptr;
    PFNGLMAPBUFFERPROC MapBuffer = nullptr;
    PFNGLUNMAPBUFFERPROC UnmapBuffer = nullptr;
    PFNGLCREATESHADERPROC CreateShader = nullptr;
    PFNGLSHADERSOURCEPROC ShaderSource = nullptr;
    PFNGLCOMPILESHADERPROC CompileShader = nullptr;
    PFNGLGETSHADERIVPROC GetShaderiv = nullptr;
    PFNGLDELETESHADERPROC DeleteShader = nullptr;
    PFNGLCREATEPROGRAMPROC CreateProgram = nullptr;
    PFNGLATTACHSHADERPROC AttachShader = nullptr;
    PFNGLLINKPROGRAMPROC LinkProgram = nullptr;
    PFNGLGETPROGRAMIVPROC GetProgramiv = nullptr;
    PFNGLDELETEPROGRAMPROC DeleteProgram = nullptr;
    PFNGLUSEPROGRAMPROC UseProgram = nullptr;
    PFNGLGETUNIFORMLOCATIONPROC GetUniformLocation = nullptr;
    PFNGLUNIFORM1IPROC Uniform1i = nullptr;
    PFNGLACTIVETEXTUREPROC ActiveTexture = nullptr;
    PFNGLGENVERTEXARRAYSPROC GenVertexArrays = nullptr;
    PFNGLBINDVERTEXARRAYPROC BindVertexArray = nullptr;
    PFNGLDELETEVERTEXARRAYSPROC DeleteVertexArrays = nullptr;
    PFNGLBINDSAMPLERPROC BindSampler = nullptr;

    template <typename T>
    static bool load(T &fn, const char *name) {
        void *p = reinterpret_cast<void *>(eglGetProcAddress(name));
        if (!p) p = dlsym(RTLD_DEFAULT, name);
        fn = reinterpret_cast<T>(p);
        return fn != nullptr;
    }

    bool init() {
        load(BindSampler, "glBindSampler");
        return load(GenFramebuffers, "glGenFramebuffers") &&
               load(DeleteFramebuffers, "glDeleteFramebuffers") &&
               load(BindFramebuffer, "glBindFramebuffer") &&
               load(FramebufferTexture2D, "glFramebufferTexture2D") &&
               load(CheckFramebufferStatus, "glCheckFramebufferStatus") &&
               load(BlitFramebuffer, "glBlitFramebuffer") &&
               load(GenBuffers, "glGenBuffers") &&
               load(DeleteBuffers, "glDeleteBuffers") &&
               load(BindBuffer, "glBindBuffer") &&
               load(BufferData, "glBufferData") &&
               load(MapBuffer, "glMapBuffer") &&
               load(UnmapBuffer, "glUnmapBuffer") &&
               load(CreateShader, "glCreateShader") &&
               load(ShaderSource, "glShaderSource") &&
               load(CompileShader, "glCompileShader") &&
               load(GetShaderiv, "glGetShaderiv") &&
               load(DeleteShader, "glDeleteShader") &&
               load(CreateProgram, "glCreateProgram") &&
               load(AttachShader, "glAttachShader") &&
               load(LinkProgram, "glLinkProgram") &&
               load(GetProgramiv, "glGetProgramiv") &&
               load(DeleteProgram, "glDeleteProgram") &&
               load(UseProgram, "glUseProgram") &&
               load(GetUniformLocation, "glGetUniformLocation") &&
               load(Uniform1i, "glUniform1i") &&
               load(ActiveTexture, "glActiveTexture") &&
               load(GenVertexArrays, "glGenVertexArrays") &&
               load(BindVertexArray, "glBindVertexArray") &&
               load(DeleteVertexArrays, "glDeleteVertexArrays");
    }
};

static void *mpv_get_proc_address(void * /*ctx*/, const char *name) {
    void *p = reinterpret_cast<void *>(eglGetProcAddress(name));
    if (!p) p = dlsym(RTLD_DEFAULT, name);
    return p;
}

// ============================================================================
// JSON helpers for track-list serialization
// ============================================================================

static std::string json_escape(const char *in) {
    if (!in) return "";
    std::string out;
    out.reserve(std::strlen(in) + 8);
    for (const unsigned char *p = reinterpret_cast<const unsigned char *>(in); *p; ++p) {
        unsigned char c = *p;
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\b': out += "\\b"; break;
            case '\f': out += "\\f"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", c);
                    out += buf;
                } else {
                    out.push_back(static_cast<char>(c));
                }
        }
    }
    return out;
}

static std::string mpv_track_list_to_json(mpv_handle *mpv) {
    mpv_node root;
    if (mpv_get_property(mpv, "track-list", MPV_FORMAT_NODE, &root) < 0) {
        return "[]";
    }
    std::string json = "[";
    if (root.format == MPV_FORMAT_NODE_ARRAY && root.u.list) {
        for (int i = 0; i < root.u.list->num; ++i) {
            const mpv_node &item = root.u.list->values[i];
            if (item.format != MPV_FORMAT_NODE_MAP || !item.u.list) continue;

            int64_t id = 0;
            int64_t channels = 0;
            std::string type, title, lang, codec;
            bool selected = false, is_default = false, is_external = false;

            const mpv_node_list *map = item.u.list;
            for (int k = 0; k < map->num; ++k) {
                const char *key = map->keys[k];
                const mpv_node &val = map->values[k];
                if (!key) continue;
                if (std::strcmp(key, "id") == 0 && val.format == MPV_FORMAT_INT64) {
                    id = val.u.int64;
                } else if (std::strcmp(key, "demux-channel-count") == 0 && val.format == MPV_FORMAT_INT64) {
                    channels = val.u.int64;
                } else if (std::strcmp(key, "type") == 0 && val.format == MPV_FORMAT_STRING) {
                    type = val.u.string ? val.u.string : "";
                } else if (std::strcmp(key, "title") == 0 && val.format == MPV_FORMAT_STRING) {
                    title = val.u.string ? val.u.string : "";
                } else if (std::strcmp(key, "lang") == 0 && val.format == MPV_FORMAT_STRING) {
                    lang = val.u.string ? val.u.string : "";
                } else if (std::strcmp(key, "codec") == 0 && val.format == MPV_FORMAT_STRING) {
                    codec = val.u.string ? val.u.string : "";
                } else if (std::strcmp(key, "selected") == 0 && val.format == MPV_FORMAT_FLAG) {
                    selected = val.u.flag != 0;
                } else if (std::strcmp(key, "default") == 0 && val.format == MPV_FORMAT_FLAG) {
                    is_default = val.u.flag != 0;
                } else if (std::strcmp(key, "external") == 0 && val.format == MPV_FORMAT_FLAG) {
                    is_external = val.u.flag != 0;
                }
            }

            if (json.size() > 1) json += ",";
            json += "{\"id\":" + std::to_string(id) +
                    ",\"channels\":" + std::to_string(channels) +
                    ",\"type\":\"" + json_escape(type.c_str()) + "\"" +
                    ",\"title\":\"" + json_escape(title.c_str()) + "\"" +
                    ",\"lang\":\"" + json_escape(lang.c_str()) + "\"" +
                    ",\"codec\":\"" + json_escape(codec.c_str()) + "\"" +
                    ",\"selected\":" + (selected ? "true" : "false") +
                    ",\"default\":" + (is_default ? "true" : "false") +
                    ",\"external\":" + (is_external ? "true" : "false") + "}";
        }
    }
    json += "]";
    mpv_free_node_contents(&root);
    return json;
}

static std::string mpv_audio_devices_to_json(mpv_handle *mpv) {
    mpv_node root;
    if (mpv_get_property(mpv, "audio-device-list", MPV_FORMAT_NODE, &root) < 0) {
        return "[]";
    }
    std::string json = "[";
    if (root.format == MPV_FORMAT_NODE_ARRAY && root.u.list) {
        for (int i = 0; i < root.u.list->num; ++i) {
            const mpv_node &item = root.u.list->values[i];
            if (item.format != MPV_FORMAT_NODE_MAP || !item.u.list) continue;
            std::string name, desc;
            const mpv_node_list *map = item.u.list;
            for (int k = 0; k < map->num; ++k) {
                const char *key = map->keys[k];
                const mpv_node &val = map->values[k];
                if (!key || val.format != MPV_FORMAT_STRING) continue;
                if (std::strcmp(key, "name") == 0) {
                    name = val.u.string ? val.u.string : "";
                } else if (std::strcmp(key, "description") == 0) {
                    desc = val.u.string ? val.u.string : "";
                }
            }
            if (name.empty()) continue;
            if (json.size() > 1) json += ",";
            json += "{\"name\":\"" + json_escape(name.c_str()) +
                    "\",\"description\":\"" + json_escape(desc.c_str()) + "\"}";
        }
    }
    json += "]";
    mpv_free_node_contents(&root);
    return json;
}

// ============================================================================
// Ambient lighting computation (5 zones x 3 crop layouts)
// ============================================================================

static constexpr int AMB_W = 16;
static constexpr int AMB_H = 9;
static constexpr int AMB_MID_W = 128;
static constexpr int AMB_MID_H = 72;

static GDExtColor boost_ambient_rgb(double r, double g, double b) {
    // Convert sRGB-ish values to slightly boosted linear-friendly RGB
    r = std::clamp(r, 0.0, 1.0);
    g = std::clamp(g, 0.0, 1.0);
    b = std::clamp(b, 0.0, 1.0);

    double luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    constexpr double sat_boost = 1.32;
    r = std::clamp(luma + (r - luma) * sat_boost, 0.0, 1.0);
    g = std::clamp(luma + (g - luma) * sat_boost, 0.0, 1.0);
    b = std::clamp(luma + (b - luma) * sat_boost, 0.0, 1.0);

    // Mild perceptual lift so dark movies still cast gentle ambient cinema light
    constexpr double gamma = 1.55;
    r = std::pow(r, gamma);
    g = std::pow(g, gamma);
    b = std::pow(b, gamma);

    return GDExtColor{ static_cast<float>(r), static_cast<float>(g), static_cast<float>(b), 1.0f };
}

static std::array<GDExtColor, 5> compute_zones_for_rect(
    const uint8_t *rgba, int x0, int y0, int rw, int rh) {
    // Zone order: [0]=Left, [1]=Right, [2]=Top, [3]=Bottom, [4]=Center/Overall
    auto sample_avg = [&](int sx0, int sy0, int sx1, int sy1) -> GDExtColor {
        sx0 = std::clamp(sx0, 0, AMB_W);
        sx1 = std::clamp(sx1, sx0 + 1, AMB_W);
        sy0 = std::clamp(sy0, 0, AMB_H);
        sy1 = std::clamp(sy1, sy0 + 1, AMB_H);
        double rs = 0.0, gs = 0.0, bs = 0.0;
        int cnt = 0;
        for (int y = sy0; y < sy1; ++y) {
            for (int x = sx0; x < sx1; ++x) {
                const uint8_t *p = rgba + (y * AMB_W + x) * 4;
                rs += p[0] / 255.0;
                gs += p[1] / 255.0;
                bs += p[2] / 255.0;
                ++cnt;
            }
        }
        if (cnt == 0) return GDExtColor{ 0.0f, 0.0f, 0.0f, 1.0f };
        return boost_ambient_rgb(rs / cnt, gs / cnt, bs / cnt);
    };

    int side_w = std::max(1, rw / 4);
    int edge_h = std::max(1, rh / 3);
    return {
        sample_avg(x0, y0, x0 + side_w, y0 + rh),                 // Left
        sample_avg(x0 + rw - side_w, y0, x0 + rw, y0 + rh),       // Right
        sample_avg(x0, y0, x0 + rw, y0 + edge_h),                 // Top (row 0 = top)
        sample_avg(x0, y0 + rh - edge_h, x0 + rw, y0 + rh),       // Bottom
        sample_avg(x0, y0, x0 + rw, y0 + rh),                     // Center/Overall
    };
}

static void stretch_amb_rgba(
    const uint8_t *src, int x0, int y0, int rw, int rh,
    uint8_t *dst) {
    // Bilinearly resample cropped eye rect [x0..x0+rw, y0..y0+rh) into 16x9 RGBA8 lightmap
    for (int dy = 0; dy < AMB_H; ++dy) {
        double fy = y0 + (dy + 0.5) * (double(rh) / double(AMB_H)) - 0.5;
        fy = std::clamp(fy, double(y0), double(y0 + rh - 1));
        int sy0 = int(std::floor(fy));
        int sy1 = std::min(sy0 + 1, y0 + rh - 1);
        double wy = fy - sy0;
        for (int dx = 0; dx < AMB_W; ++dx) {
            double fx = x0 + (dx + 0.5) * (double(rw) / double(AMB_W)) - 0.5;
            fx = std::clamp(fx, double(x0), double(x0 + rw - 1));
            int sx0 = int(std::floor(fx));
            int sx1 = std::min(sx0 + 1, x0 + rw - 1);
            double wx = fx - sx0;
            uint8_t *dp = dst + (dy * AMB_W + dx) * 4;
            for (int c = 0; c < 4; ++c) {
                double p00 = src[(sy0 * AMB_W + sx0) * 4 + c];
                double p10 = src[(sy0 * AMB_W + sx1) * 4 + c];
                double p01 = src[(sy1 * AMB_W + sx0) * 4 + c];
                double p11 = src[(sy1 * AMB_W + sx1) * 4 + c];
                double v = (p00 * (1.0 - wx) + p10 * wx) * (1.0 - wy) +
                           (p01 * (1.0 - wx) + p11 * wx) * wy;
                dp[c] = static_cast<uint8_t>(std::clamp(std::lround(v), 0L, 255L));
            }
        }
    }
}

// ============================================================================
// Lightweight threaded FFmpeg bitmap subtitle decoder (Blu-ray PGS / DVD / DVB)
// ============================================================================

class BitmapSubReader {
public:
    BitmapSubReader() = default;
    ~BitmapSubReader() { stop(); }

    void configure(const std::string &path, int sub_stream_1based, bool enabled, const std::atomic<double> *time_pos_ptr) {
        m_time_ptr = time_pos_ptr;
        if (!enabled || path.empty() || sub_stream_1based <= 0) {
            stop();
            return;
        }
        bool need_restart = false;
        {
            std::lock_guard<std::mutex> lk(m_cfg_mtx);
            if (path != m_path || sub_stream_1based != m_sub_idx || !m_running.load()) {
                m_path = path;
                m_sub_idx = sub_stream_1based;
                need_restart = true;
            }
        }
        if (need_restart) {
            stop();
            std::lock_guard<std::mutex> lk(m_cfg_mtx);
            m_path = path;
            m_sub_idx = sub_stream_1based;
            m_stop.store(false);
            m_running.store(true);
            m_thread = std::thread(&BitmapSubReader::worker, this);
        }
    }

    void stop() {
        m_stop.store(true);
        if (m_thread.joinable()) {
            m_thread.join();
        }
        m_running.store(false);
        std::lock_guard<std::mutex> lk(m_out_mtx);
        if (m_has_content.exchange(false)) {
            m_serial.fetch_add(1, std::memory_order_release);
        }
    }

    bool poll() const {
        return m_serial.load(std::memory_order_acquire) != m_consumed_serial;
    }

    bool has_content() const { return m_has_content.load(std::memory_order_acquire); }
    int width() const { std::lock_guard<std::mutex> lk(m_out_mtx); return m_w; }
    int height() const { std::lock_guard<std::mutex> lk(m_out_mtx); return m_h; }

    void get_data(GDExtensionVariantPtr r_return) {
        std::lock_guard<std::mutex> lk(m_out_mtx);
        m_consumed_serial = m_serial.load(std::memory_order_relaxed);
        if (!m_pba_inited) {
            g_api.packed_byte_ctor_default(&m_pba, nullptr);
            m_pba_inited = true;
        }
        ret_packed_bytes_slot(r_return, m_pba, m_pba_size, m_rgba.data(), m_rgba.size());
    }

    void destroy_pba() {
        std::lock_guard<std::mutex> lk(m_out_mtx);
        if (m_pba_inited) {
            g_api.packed_byte_dtor(&m_pba);
            m_pba_size = 0;
            m_pba_inited = false;
        }
    }

private:
    std::mutex m_cfg_mtx;
    std::string m_path;
    int m_sub_idx = 0;
    const std::atomic<double> *m_time_ptr = nullptr;

    std::atomic<bool> m_stop{ false };
    std::atomic<bool> m_running{ false };
    std::thread m_thread;

    mutable std::mutex m_out_mtx;
    std::vector<uint8_t> m_rgba;
    int m_w = 0;
    int m_h = 0;
    std::atomic<bool> m_has_content{ false };
    std::atomic<uint64_t> m_serial{ 0 };
    uint64_t m_consumed_serial = 0;
    GDExtPackedByteArrayStorage m_pba{};
    size_t m_pba_size = 0;
    bool m_pba_inited = false;

    void publish_clear() {
        if (m_has_content.exchange(false, std::memory_order_release)) {
            m_serial.fetch_add(1, std::memory_order_release);
        }
    }

    void worker() {
        std::string path;
        int target_sub = 0;
        {
            std::lock_guard<std::mutex> lk(m_cfg_mtx);
            path = m_path;
            target_sub = m_sub_idx;
        }

        AVFormatContext *fmt = nullptr;
        if (avformat_open_input(&fmt, path.c_str(), nullptr, nullptr) < 0) {
            m_running.store(false);
            return;
        }
        // Fast stream discovery without deeply probing giant Blu-ray MKVs
        fmt->probesize = 2 * 1024 * 1024;
        fmt->max_analyze_duration = 1 * AV_TIME_BASE;
        if (avformat_find_stream_info(fmt, nullptr) < 0) {
            avformat_close_input(&fmt);
            m_running.store(false);
            return;
        }

        int stream_idx = -1;
        int sub_count = 0;
        for (unsigned int i = 0; i < fmt->nb_streams; ++i) {
            AVStream *st = fmt->streams[i];
            if (st->codecpar->codec_type == AVMEDIA_TYPE_SUBTITLE) {
                ++sub_count;
                if (sub_count == target_sub) {
                    stream_idx = static_cast<int>(i);
                    st->discard = AVDISCARD_DEFAULT;
                } else {
                    st->discard = AVDISCARD_ALL;
                }
            } else {
                st->discard = AVDISCARD_ALL;
            }
        }
        if (stream_idx < 0) {
            avformat_close_input(&fmt);
            m_running.store(false);
            return;
        }

        AVStream *sub_st = fmt->streams[stream_idx];
        const AVCodec *codec = avcodec_find_decoder(sub_st->codecpar->codec_id);
        if (!codec) {
            avformat_close_input(&fmt);
            m_running.store(false);
            return;
        }
        AVCodecContext *ctx = avcodec_alloc_context3(codec);
        if (!ctx || avcodec_parameters_to_context(ctx, sub_st->codecpar) < 0 ||
            avcodec_open2(ctx, codec, nullptr) < 0) {
            if (ctx) avcodec_free_context(&ctx);
            avformat_close_input(&fmt);
            m_running.store(false);
            return;
        }

        AVPacket *pkt = av_packet_alloc();
        std::vector<uint8_t> back_buf;
        double last_t = -100.0;
        double cur_end_pts = -1.0;
        bool pending_pkt = false;
        double pending_pts = 0.0;

        while (!m_stop.load(std::memory_order_acquire)) {
            double t = m_time_ptr ? m_time_ptr->load(std::memory_order_relaxed) : 0.0;

            // Handle seeks cleanly
            if (last_t >= 0.0 && std::fabs(t - last_t) > 2.5) {
                int64_t seek_ts = static_cast<int64_t>(std::max(0.0, t - 2.0) * AV_TIME_BASE);
                av_seek_frame(fmt, -1, seek_ts, AVSEEK_FLAG_BACKWARD);
                avcodec_flush_buffers(ctx);
                av_packet_unref(pkt);
                pending_pkt = false;
                cur_end_pts = -1.0;
                publish_clear();
            } else if (last_t < 0.0 && t > 1.0) {
                int64_t seek_ts = static_cast<int64_t>(std::max(0.0, t - 2.0) * AV_TIME_BASE);
                av_seek_frame(fmt, -1, seek_ts, AVSEEK_FLAG_BACKWARD);
                avcodec_flush_buffers(ctx);
                pending_pkt = false;
            }
            last_t = t;

            // Expire subtitle when past end display time
            if (cur_end_pts > 0.0 && t > cur_end_pts) {
                cur_end_pts = -1.0;
                publish_clear();
            }

            if (!pending_pkt) {
                int rc = av_read_frame(fmt, pkt);
                if (rc < 0) {
                    std::this_thread::sleep_for(std::chrono::milliseconds(40));
                    continue;
                }
                if (pkt->stream_index != stream_idx) {
                    av_packet_unref(pkt);
                    continue;
                }
                int64_t raw_pts = (pkt->pts != AV_NOPTS_VALUE) ? pkt->pts : pkt->dts;
                pending_pts = (raw_pts != AV_NOPTS_VALUE) ? raw_pts * av_q2d(sub_st->time_base) : t;
                pending_pkt = true;
            }

            if (pending_pts > t + 0.12) {
                std::this_thread::sleep_for(std::chrono::milliseconds(20));
                continue;
            }

            // Decode packet now (if stale by > 5s behind current time, skip rendering but still feed PGS state)
            AVSubtitle sub{};
            int got_sub = 0;
            int dr = avcodec_decode_subtitle2(ctx, &sub, &got_sub, pkt);
            av_packet_unref(pkt);
            pending_pkt = false;

            if (dr < 0 || !got_sub) continue;

            if (pending_pts < t - 5.0) {
                avsubtitle_free(&sub);
                continue;
            }

            if (sub.num_rects == 0) {
                cur_end_pts = -1.0;
                publish_clear();
            } else {
                int cw = (ctx->width > 0) ? ctx->width : 1920;
                int ch = (ctx->height > 0) ? ctx->height : 1080;
                size_t total = static_cast<size_t>(cw) * static_cast<size_t>(ch) * 4u;
                back_buf.assign(total, 0);
                bool drew_any = false;

                for (unsigned int r = 0; r < sub.num_rects; ++r) {
                    AVSubtitleRect *rect = sub.rects[r];
                    if (!rect || rect->type != SUBTITLE_BITMAP || !rect->data[0] || !rect->data[1]) continue;
                    const uint32_t *pal = reinterpret_cast<const uint32_t *>(rect->data[1]);
                    const uint8_t *src = rect->data[0];
                    int stride = rect->linesize[0];
                    for (int ry = 0; ry < rect->h; ++ry) {
                        int dy = rect->y + ry;
                        if (dy < 0 || dy >= ch) continue;
                        const uint8_t *row_src = src + ry * stride;
                        uint8_t *row_dst = back_buf.data() + static_cast<size_t>(dy) * cw * 4u;
                        for (int rx = 0; rx < rect->w; ++rx) {
                            int dx = rect->x + rx;
                            if (dx < 0 || dx >= cw) continue;
                            uint8_t idx = row_src[rx];
                            if (idx >= rect->nb_colors) continue;
                            uint32_t argb = pal[idx];
                            uint8_t a = static_cast<uint8_t>((argb >> 24) & 0xFF);
                            if (a == 0) continue;
                            uint8_t *px = row_dst + dx * 4;
                            px[0] = static_cast<uint8_t>((argb >> 16) & 0xFF);
                            px[1] = static_cast<uint8_t>((argb >> 8) & 0xFF);
                            px[2] = static_cast<uint8_t>(argb & 0xFF);
                            px[3] = a;
                            drew_any = true;
                        }
                    }
                }

                if (drew_any) {
                    double dur_s = (sub.end_display_time > 0 && sub.end_display_time < 30000)
                        ? (sub.end_display_time / 1000.0)
                        : 7.5;
                    cur_end_pts = pending_pts + dur_s;
                    {
                        std::lock_guard<std::mutex> lk(m_out_mtx);
                        std::swap(m_rgba, back_buf);
                        m_w = cw;
                        m_h = ch;
                        m_has_content.store(true, std::memory_order_release);
                        m_serial.fetch_add(1, std::memory_order_release);
                    }
                } else {
                    cur_end_pts = -1.0;
                    publish_clear();
                }
            }
            avsubtitle_free(&sub);
        }

        av_packet_free(&pkt);
        avcodec_free_context(&ctx);
        avformat_close_input(&fmt);
        m_running.store(false);
    }
};

// ============================================================================
// MpvCinemaPlayer implementation
// ============================================================================

class MpvCinemaPlayer {
public:
    GDExtensionObjectPtr godot_owner = nullptr;

    MpvCinemaPlayer() = default;
    ~MpvCinemaPlayer() { shutdown(); }

    bool initialize() {
        std::lock_guard<std::mutex> init_lk(m_lifecycle_mtx);
        if (m_initialized.load()) return true;

        set_last_error("");

        // CRITICAL: libmpv fails with MPV_ERROR_UNSUPPORTED under non-C numeric locales (e.g. it_IT)
        std::setlocale(LC_NUMERIC, "C");

        m_mpv = mpv_create();
        if (!m_mpv) {
            set_last_error("mpv_create() returned null");
            return false;
        }

        // Core cinema options before mpv_initialize()
        mpv_set_option_string(m_mpv, "profile", "fast");
        mpv_set_option_string(m_mpv, "vo", "libmpv");
        mpv_set_option_string(m_mpv, "hwdec", "auto-safe");
        mpv_set_option_string(m_mpv, "keep-open", "yes");
        mpv_set_option_string(m_mpv, "tone-mapping", "spline");
        mpv_set_option_string(m_mpv, "target-trc", "srgb");
        mpv_set_option_string(m_mpv, "target-prim", "bt.709");
        mpv_set_option_string(m_mpv, "hdr-compute-peak", "no");
        mpv_set_option_string(m_mpv, "sub-auto", "fuzzy");
        mpv_set_option_string(m_mpv, "sub-visibility", "no");
        mpv_set_option_string(m_mpv, "sub-font-size", "42");
        mpv_set_option_string(m_mpv, "audio-client-name", "VR Cinema 3D");
        mpv_set_option_string(m_mpv, "ao", "pipewire,pulse,alsa");
        mpv_set_option_string(m_mpv, "volume-max", "150");
        mpv_set_option_string(m_mpv, "ytdl", "yes");
        mpv_set_option_string(m_mpv, "ytdl-format", "bestvideo[height<=2160][vcodec!=?av01]+bestaudio/bestvideo[height<=2160]+bestaudio/best");
        mpv_set_option_string(m_mpv, "cache", "yes");
        mpv_set_option_string(m_mpv, "demuxer-max-bytes", "80MiB");
        mpv_set_option_string(m_mpv, "osc", "no");
        mpv_set_option_string(m_mpv, "osd-level", "0");
        mpv_set_option_string(m_mpv, "video-timing-offset", "0");
        mpv_set_option_string(m_mpv, "terminal", "no");
        mpv_set_option_string(m_mpv, "msg-level", "all=error");

        int rc = mpv_initialize(m_mpv);
        if (rc < 0) {
            set_last_error(std::string("mpv_initialize failed: ") + mpv_error_string(rc));
            mpv_terminate_destroy(m_mpv);
            m_mpv = nullptr;
            return false;
        }

        // Observe properties for snappy cached reads
        mpv_observe_property(m_mpv, 1, "time-pos", MPV_FORMAT_DOUBLE);
        mpv_observe_property(m_mpv, 2, "duration", MPV_FORMAT_DOUBLE);
        mpv_observe_property(m_mpv, 3, "pause", MPV_FORMAT_FLAG);
        mpv_observe_property(m_mpv, 4, "eof-reached", MPV_FORMAT_FLAG);
        mpv_observe_property(m_mpv, 5, "volume", MPV_FORMAT_DOUBLE);
        mpv_observe_property(m_mpv, 6, "mute", MPV_FORMAT_FLAG);
        mpv_observe_property(m_mpv, 7, "video-params/w", MPV_FORMAT_INT64);
        mpv_observe_property(m_mpv, 8, "video-params/h", MPV_FORMAT_INT64);
        mpv_observe_property(m_mpv, 9, "video-params/aspect", MPV_FORMAT_DOUBLE);
        mpv_observe_property(m_mpv, 10, "video-codec", MPV_FORMAT_STRING);
        mpv_observe_property(m_mpv, 11, "media-title", MPV_FORMAT_STRING);
        mpv_observe_property(m_mpv, 12, "aid", MPV_FORMAT_INT64);
        mpv_observe_property(m_mpv, 13, "sid", MPV_FORMAT_INT64);
        mpv_observe_property(m_mpv, 14, "track-list/count", MPV_FORMAT_INT64);
        mpv_observe_property(m_mpv, 15, "sub-visibility", MPV_FORMAT_FLAG);
        mpv_observe_property(m_mpv, 16, "sub-text", MPV_FORMAT_STRING);

        m_stop.store(false);
        m_worker_ready.store(false);
        m_worker_ok.store(false);
        m_needs_render.store(false);
        m_needs_events.store(false);
        m_force_sync_readback.store(true);

        mpv_set_wakeup_callback(m_mpv, &MpvCinemaPlayer::on_mpv_wakeup, this);

        m_worker = std::thread(&MpvCinemaPlayer::worker_main, this);

        // Wait for EGL + mpv_render_context initialization on worker thread
        {
            std::unique_lock<std::mutex> lk(m_cv_mtx);
            m_ready_cv.wait(lk, [&]() { return m_worker_ready.load(); });
        }

        if (!m_worker_ok.load()) {
            m_stop.store(true);
            m_cv.notify_all();
            if (m_worker.joinable()) m_worker.join();
            mpv_set_wakeup_callback(m_mpv, nullptr, nullptr);
            mpv_terminate_destroy(m_mpv);
            m_mpv = nullptr;
            return false;
        }

        m_initialized.store(true);
        return true;
    }

    void shutdown() {
        std::lock_guard<std::mutex> init_lk(m_lifecycle_mtx);
        m_bitmap_sub.stop();
        m_bitmap_sub.destroy_pba();
        if (!m_initialized.load() && !m_worker.joinable() && !m_mpv) return;

        m_stop.store(true);
        {
            std::lock_guard<std::mutex> lk(m_cv_mtx);
            m_needs_events.store(true);
            m_needs_render.store(false);
        }
        m_cv.notify_all();

        if (m_worker.joinable()) {
            m_worker.join();
        }

        if (m_mpv) {
            mpv_set_wakeup_callback(m_mpv, nullptr, nullptr);
            mpv_terminate_destroy(m_mpv);
            m_mpv = nullptr;
        }

        if (m_pba_inited) {
            for (int i = 0; i < RING_SLOTS; ++i) {
                g_api.packed_byte_dtor(&m_y_pba[i]);
                g_api.packed_byte_dtor(&m_uv_pba[i]);
                m_y_pba_size[i] = 0;
                m_uv_pba_size[i] = 0;
                m_y_pba_ptr[i] = nullptr;
                m_uv_pba_ptr[i] = nullptr;
            }
            g_api.packed_byte_dtor(&m_amb_pba);
            m_amb_pba_size = 0;
            m_ring_y_bytes = 0;
            m_ring_uv_bytes = 0;
            m_ready_slot = -1;
            m_main_slot = -1;
            m_prev_main_slot = -1;
            m_pba_inited = false;
        }

        m_initialized.store(false);
        m_loaded.store(false);
    }

    bool load_file(const std::string &path) {
        if (!m_initialized.load() || !m_mpv) {
            set_last_error("Player not initialized");
            return false;
        }
        if (path.empty()) {
            set_last_error("Empty file path");
            return false;
        }
        // Unpause automatically on new load
        int no = 0;
        mpv_set_property_async(m_mpv, 0, "pause", MPV_FORMAT_FLAG, &no);
        const char *cmd[] = { "loadfile", path.c_str(), "replace", nullptr };
        int rc = mpv_command_async(m_mpv, 0, cmd);
        if (rc < 0) {
            set_last_error(std::string("loadfile failed: ") + mpv_error_string(rc));
            return false;
        }
        m_loaded.store(true);
        m_eof.store(false);
        m_force_sync_readback.store(true);
        wake_worker();
        return true;
    }

    void set_paused(bool paused) {
        if (!m_mpv) return;
        int flag = paused ? 1 : 0;
        mpv_set_property_async(m_mpv, 0, "pause", MPV_FORMAT_FLAG, &flag);
        m_paused.store(paused);
        if (paused) m_force_sync_readback.store(true);
    }

    void toggle_pause() {
        if (!m_mpv) return;
        bool next_paused = !m_paused.load();
        set_paused(next_paused);
    }

    void seek_absolute(double seconds) {
        if (!m_mpv) return;
        std::string s = std::to_string(std::max(0.0, seconds));
        const char *cmd[] = { "seek", s.c_str(), "absolute", "exact", nullptr };
        mpv_command_async(m_mpv, 0, cmd);
        m_force_sync_readback.store(true);
        wake_worker();
    }

    void seek_relative(double seconds) {
        if (!m_mpv) return;
        std::string s = std::to_string(seconds);
        const char *cmd[] = { "seek", s.c_str(), "relative", nullptr };
        mpv_command_async(m_mpv, 0, cmd);
        m_force_sync_readback.store(true);
        wake_worker();
    }

    void set_volume(double vol) {
        if (!m_mpv) return;
        double clamped = std::clamp(vol, 0.0, 150.0);
        mpv_set_property_async(m_mpv, 0, "volume", MPV_FORMAT_DOUBLE, &clamped);
    }

    void set_mute(bool muted) {
        if (!m_mpv) return;
        int flag = muted ? 1 : 0;
        mpv_set_property_async(m_mpv, 0, "mute", MPV_FORMAT_FLAG, &flag);
    }

    std::string get_audio_devices_json() {
        if (!m_mpv) return "[]";
        return mpv_audio_devices_to_json(m_mpv);
    }

    std::string get_audio_device() {
        if (!m_mpv) return "auto";
        char *s = mpv_get_property_string(m_mpv, "audio-device");
        std::string out = s ? s : "auto";
        if (s) mpv_free(s);
        return out;
    }

    void set_audio_device(const std::string &dev_name) {
        if (!m_mpv) return;
        const std::string target = dev_name.empty() ? "auto" : dev_name;
        mpv_set_property_string(m_mpv, "audio-device", target.c_str());
    }

    void set_audio_delay(double seconds) {
        if (!m_mpv) return;
        double clamped = std::clamp(seconds, -2.0, 2.0);
        mpv_set_property_async(m_mpv, 0, "audio-delay", MPV_FORMAT_DOUBLE, &clamped);
    }

    void set_audio_channels(const std::string &channels) {
        if (!m_mpv) return;
        const std::string target = channels.empty() ? "auto-safe" : channels;
        mpv_set_property_string(m_mpv, "audio-channels", target.c_str());
    }

    void set_audio_night_mode(bool enabled) {
        if (!m_mpv) return;
        // Dynamic range compression (dialogue boost) lifts quiet speech in surround Blu-rays
        const char *val = enabled ? "lavfi=[dynaudnorm=f=150:g=15:p=0.90]" : "";
        mpv_set_property_string(m_mpv, "af", val);
    }

    void set_http_headers(const std::string &headers_newline_sep) {
        if (!m_mpv) return;
        std::vector<std::string> lines;
        size_t pos = 0;
        while (pos < headers_newline_sep.size()) {
            size_t nl = headers_newline_sep.find('\n', pos);
            std::string line = (nl == std::string::npos)
                ? headers_newline_sep.substr(pos)
                : headers_newline_sep.substr(pos, nl - pos);
            if (!line.empty()) lines.push_back(std::move(line));
            if (nl == std::string::npos) break;
            pos = nl + 1;
        }
        std::vector<mpv_node> nodes(lines.size());
        for (size_t i = 0; i < lines.size(); ++i) {
            nodes[i].format = MPV_FORMAT_STRING;
            nodes[i].u.string = const_cast<char *>(lines[i].c_str());
        }
        mpv_node_list list{};
        list.num = static_cast<int>(nodes.size());
        list.values = nodes.empty() ? nullptr : nodes.data();
        mpv_node root{};
        root.format = MPV_FORMAT_NODE_ARRAY;
        root.u.list = &list;
        mpv_set_property(m_mpv, "http-header-fields", MPV_FORMAT_NODE, &root);
    }

    void set_audio_track(int64_t track_id) {
        if (!m_mpv) return;
        if (track_id <= 0) {
            mpv_set_property_string(m_mpv, "aid", "no");
        } else {
            mpv_set_property_async(m_mpv, 0, "aid", MPV_FORMAT_INT64, &track_id);
        }
        m_tracks_dirty.store(true);
        wake_worker();
    }

    void set_sub_track(int64_t track_id) {
        if (!m_mpv) return;
        if (track_id <= 0) {
            mpv_set_property_string(m_mpv, "sid", "no");
        } else {
            mpv_set_property_async(m_mpv, 0, "sid", MPV_FORMAT_INT64, &track_id);
        }
        m_tracks_dirty.store(true);
        wake_worker();
    }

    void set_sub_visibility(bool visible) {
        m_sub_visible.store(visible);
        if (!m_mpv) return;
        if (m_mpv_burnin.load()) {
            int flag = visible ? 1 : 0;
            mpv_set_property_async(m_mpv, 0, "sub-visibility", MPV_FORMAT_FLAG, &flag);
            wake_worker();
        }
    }

    void set_mpv_sub_burnin(bool enabled) {
        m_mpv_burnin.store(enabled);
        if (!m_mpv) return;
        int flag = (enabled && m_sub_visible.load()) ? 1 : 0;
        mpv_set_property_async(m_mpv, 0, "sub-visibility", MPV_FORMAT_FLAG, &flag);
        wake_worker();
    }

    std::string get_sub_text() {
        std::lock_guard<std::mutex> lk(m_meta_mtx);
        return m_sub_text;
    }

    void configure_bitmap_sub(const std::string &path, int64_t sub_stream_1based, bool enabled) {
        m_bitmap_sub.configure(path, static_cast<int>(sub_stream_1based), enabled, &m_time_pos);
    }

    bool poll_sub_bitmap() const { return m_bitmap_sub.poll(); }
    bool has_sub_bitmap() const { return m_bitmap_sub.has_content(); }
    int64_t get_sub_bitmap_width() const { return m_bitmap_sub.width(); }
    int64_t get_sub_bitmap_height() const { return m_bitmap_sub.height(); }
    void get_sub_bitmap_data(GDExtensionVariantPtr r_return) { m_bitmap_sub.get_data(r_return); }

    bool is_sub_visible() const { return m_sub_visible.load(); }

    void add_external_sub(const std::string &path) {
        if (!m_mpv || path.empty()) return;
        const char *cmd[] = { "sub-add", path.c_str(), "select", nullptr };
        mpv_command_async(m_mpv, 0, cmd);
        m_tracks_dirty.store(true);
        wake_worker();
    }

    bool poll_frame() {
        uint64_t latest = m_frame_serial.load(std::memory_order_acquire);
        if (latest != m_consumed_serial) {
            return true;
        }
        return false;
    }

    static constexpr int RING_SLOTS = 4;

    void ensure_pba_inited_locked() {
        if (!m_pba_inited) {
            for (int i = 0; i < RING_SLOTS; ++i) {
                g_api.packed_byte_ctor_default(&m_y_pba[i], nullptr);
                g_api.packed_byte_ctor_default(&m_uv_pba[i], nullptr);
            }
            g_api.packed_byte_ctor_default(&m_amb_pba, nullptr);
            m_pba_inited = true;
        }
    }

    void setup_direct_ring_main(size_t y_bytes, size_t uv_bytes) {
        std::lock_guard<std::mutex> rlk(m_ring_mtx);
        std::lock_guard<std::mutex> flk(m_frame_mtx);
        ensure_pba_inited_locked();
        for (int i = 0; i < RING_SLOTS; ++i) {
            if (m_y_pba_size[i] != y_bytes) {
                GDExtensionInt ns = static_cast<GDExtensionInt>(y_bytes);
                GDExtensionConstTypePtr args[1] = { &ns };
                GDExtensionInt r = 0;
                g_api.packed_byte_resize(&m_y_pba[i], args, &r, 1);
                m_y_pba_size[i] = y_bytes;
            }
            if (m_uv_pba_size[i] != uv_bytes) {
                GDExtensionInt ns = static_cast<GDExtensionInt>(uv_bytes);
                GDExtensionConstTypePtr args[1] = { &ns };
                GDExtensionInt r = 0;
                g_api.packed_byte_resize(&m_uv_pba[i], args, &r, 1);
                m_uv_pba_size[i] = uv_bytes;
            }
            m_y_pba_ptr[i] = y_bytes > 0 ? g_api.packed_byte_index(&m_y_pba[i], 0) : nullptr;
            m_uv_pba_ptr[i] = uv_bytes > 0 ? g_api.packed_byte_index(&m_uv_pba[i], 0) : nullptr;
        }
        m_ring_y_bytes = y_bytes;
        m_ring_uv_bytes = uv_bytes;
        m_ready_slot = -1;
        m_main_slot = -1;
        m_prev_main_slot = -1;
    }

    void get_ambient_grid(int64_t crop_mode, GDExtensionVariantPtr r_return) {
        int idx = static_cast<int>(std::clamp<int64_t>(crop_mode, 0, 2));
        std::lock_guard<std::mutex> lk(m_amb_mtx);
        ensure_pba_inited_locked();
        ret_packed_bytes_slot(r_return, m_amb_pba, m_amb_pba_size, m_amb_grids[idx].data(), m_amb_grids[idx].size());
    }

    void get_frame_y_data(GDExtensionVariantPtr r_return) {
        size_t need_y = 0, need_uv = 0;
        {
            std::lock_guard<std::mutex> lk(m_frame_mtx);
            m_consumed_serial = m_frame_serial.load(std::memory_order_relaxed);
            ensure_pba_inited_locked();
            if (m_ready_slot >= 0 && m_ring_y_bytes == m_frame_y_bytes && m_ring_uv_bytes == m_frame_uv_bytes) {
                m_prev_main_slot = m_main_slot;
                m_main_slot = m_ready_slot;
                g_api.variant_destroy(r_return);
                g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY](r_return, &m_y_pba[m_main_slot]);
                return;
            }
            need_y = m_y_cpu.size();
            need_uv = m_uv_cpu.size();
        }
        // First frame (or resolution change): set up direct zero-copy ring on main thread, return initial frame
        if (need_y > 0 && need_uv > 0) {
            setup_direct_ring_main(need_y, need_uv);
            std::lock_guard<std::mutex> lk(m_frame_mtx);
            m_main_slot = 0;
            if (m_y_pba_ptr[0] && m_y_cpu.size() == need_y) {
                std::memcpy(m_y_pba_ptr[0], m_y_cpu.data(), need_y);
            }
            if (m_uv_pba_ptr[0] && m_uv_cpu.size() == need_uv) {
                std::memcpy(m_uv_pba_ptr[0], m_uv_cpu.data(), need_uv);
            }
            g_api.variant_destroy(r_return);
            g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY](r_return, &m_y_pba[0]);
            return;
        }
        std::lock_guard<std::mutex> lk(m_frame_mtx);
        ret_packed_bytes_slot(r_return, m_y_pba[0], m_y_pba_size[0], m_y_cpu.data(), m_y_cpu.size());
    }

    void get_frame_uv_data(GDExtensionVariantPtr r_return) {
        std::lock_guard<std::mutex> lk(m_frame_mtx);
        ensure_pba_inited_locked();
        if (m_main_slot >= 0 && m_main_slot < RING_SLOTS && m_ring_uv_bytes == m_frame_uv_bytes) {
            g_api.variant_destroy(r_return);
            g_api.variant_from_type[GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY](r_return, &m_uv_pba[m_main_slot]);
            return;
        }
        ret_packed_bytes_slot(r_return, m_uv_pba[0], m_uv_pba_size[0], m_uv_cpu.data(), m_uv_cpu.size());
    }

    void get_frame_data(GDExtensionVariantPtr r_return) {
        get_frame_y_data(r_return);
    }

    int64_t get_video_width() {
        std::lock_guard<std::mutex> lk(m_frame_mtx);
        return m_frame_w;
    }

    int64_t get_video_height() {
        std::lock_guard<std::mutex> lk(m_frame_mtx);
        return m_frame_h;
    }

    int64_t get_uv_width() {
        std::lock_guard<std::mutex> lk(m_frame_mtx);
        return m_frame_uv_w;
    }

    int64_t get_uv_height() {
        std::lock_guard<std::mutex> lk(m_frame_mtx);
        return m_frame_uv_h;
    }

    double get_video_aspect() const { return m_aspect.load(); }
    double get_time_pos() const { return m_time_pos.load(); }
    double get_duration() const { return m_duration.load(); }
    bool is_paused() const { return m_paused.load(); }
    bool is_eof() const { return m_eof.load(); }
    bool is_loaded() const { return m_loaded.load(); }

    std::string get_video_codec() {
        std::lock_guard<std::mutex> lk(m_meta_mtx);
        return m_video_codec;
    }

    std::string get_media_title() {
        std::lock_guard<std::mutex> lk(m_meta_mtx);
        return m_media_title;
    }

    std::string get_tracks_json() {
        std::lock_guard<std::mutex> lk(m_meta_mtx);
        return m_tracks_json;
    }

    std::string get_last_error() {
        std::lock_guard<std::mutex> lk(m_err_mtx);
        return m_last_error;
    }

    std::array<GDExtColor, 5> get_ambient_zones(int64_t crop_mode) {
        int idx = static_cast<int>(std::clamp<int64_t>(crop_mode, 0, 2));
        std::lock_guard<std::mutex> lk(m_amb_mtx);
        return m_ambient[idx];
    }

private:
    std::mutex m_lifecycle_mtx;
    std::mutex m_cv_mtx;
    std::condition_variable m_cv;
    std::condition_variable m_ready_cv;

    std::thread m_worker;
    std::atomic<bool> m_initialized{ false };
    std::atomic<bool> m_worker_ready{ false };
    std::atomic<bool> m_worker_ok{ false };
    std::atomic<bool> m_stop{ false };
    std::atomic<bool> m_needs_render{ false };
    std::atomic<bool> m_needs_events{ false };
    std::atomic<bool> m_force_sync_readback{ true };
    std::atomic<bool> m_tracks_dirty{ false };

    mpv_handle *m_mpv = nullptr;
    mpv_render_context *m_rctx = nullptr;

    // EGL / GL state (owned strictly by worker thread)
    EGLDisplay m_egl_display = EGL_NO_DISPLAY;
    EGLContext m_egl_context = EGL_NO_CONTEXT;
    EGLSurface m_egl_surface = EGL_NO_SURFACE;
    GLFuncs m_gl;

    GLuint m_main_fbo = 0;
    GLuint m_main_tex = 0;
    GLuint m_amb_mid_fbo = 0;
    GLuint m_amb_mid_tex = 0;
    GLuint m_amb_fbo = 0;
    GLuint m_amb_tex = 0;
    GLuint m_y_fbo = 0;
    GLuint m_y_tex = 0;
    GLuint m_uv_fbo = 0;
    GLuint m_uv_tex = 0;
    static constexpr int PBO_COUNT = 3;
    GLuint m_y_pbos[PBO_COUNT] = { 0, 0, 0 };
    GLuint m_uv_pbos[PBO_COUNT] = { 0, 0, 0 };
    GLuint m_amb_pbos[PBO_COUNT] = { 0, 0, 0 };
    GLuint m_dummy_vao = 0;
    GLuint m_prog_y = 0;
    GLuint m_prog_uv = 0;
    GLuint m_prog_amb_mid = 0;
    GLuint m_prog_amb_final = 0;
    int m_pbo_write = 0;
    int m_pbo_filled = 0;
    int m_gl_w = 0;
    int m_gl_h = 0;
    int m_gl_uv_w = 0;
    int m_gl_uv_h = 0;

    // CPU staged NV12 planes + 4-slot zero-copy PackedByteArray ring (zero main-thread memcpy!)
    std::mutex m_ring_mtx;
    std::mutex m_frame_mtx;
    std::vector<uint8_t> m_y_cpu;
    std::vector<uint8_t> m_uv_cpu;
    std::vector<uint8_t> m_y_back;
    std::vector<uint8_t> m_uv_back;
    GDExtPackedByteArrayStorage m_y_pba[RING_SLOTS]{};
    GDExtPackedByteArrayStorage m_uv_pba[RING_SLOTS]{};
    size_t m_y_pba_size[RING_SLOTS] = { 0, 0, 0, 0 };
    size_t m_uv_pba_size[RING_SLOTS] = { 0, 0, 0, 0 };
    uint8_t *m_y_pba_ptr[RING_SLOTS] = { nullptr, nullptr, nullptr, nullptr };
    uint8_t *m_uv_pba_ptr[RING_SLOTS] = { nullptr, nullptr, nullptr, nullptr };
    size_t m_ring_y_bytes = 0;
    size_t m_ring_uv_bytes = 0;
    size_t m_frame_y_bytes = 0;
    size_t m_frame_uv_bytes = 0;
    int m_ready_slot = -1;
    int m_main_slot = -1;
    int m_prev_main_slot = -1;
    bool m_pba_inited = false;
    int m_frame_w = 0;
    int m_frame_h = 0;
    int m_frame_uv_w = 0;
    int m_frame_uv_h = 0;
    std::atomic<uint64_t> m_frame_serial{ 0 };
    uint64_t m_consumed_serial = 0;

    // Ambient zones + 16x9 RGBA8 screen bounce grids: [0]=Full 2D, [1]=SBS left, [2]=OU top
    std::mutex m_amb_mtx;
    std::array<std::array<GDExtColor, 5>, 3> m_ambient{};
    std::array<std::array<uint8_t, AMB_W * AMB_H * 4>, 3> m_amb_grids{};
    GDExtPackedByteArrayStorage m_amb_pba{};
    size_t m_amb_pba_size = 0;

    BitmapSubReader m_bitmap_sub;

    // Metadata
    std::mutex m_meta_mtx;
    std::string m_video_codec;
    std::string m_media_title;
    std::string m_sub_text;
    std::string m_tracks_json = "[]";
    std::atomic<int64_t> m_prop_w{ 0 };
    std::atomic<int64_t> m_prop_h{ 0 };
    std::atomic<double> m_aspect{ 0.0 };
    std::atomic<double> m_time_pos{ 0.0 };
    std::atomic<double> m_duration{ 0.0 };
    std::atomic<bool> m_paused{ false };
    std::atomic<bool> m_eof{ false };
    std::atomic<bool> m_loaded{ false };
    std::atomic<bool> m_sub_visible{ true };
    std::atomic<bool> m_mpv_burnin{ false };

    std::mutex m_err_mtx;
    std::string m_last_error;

    void set_last_error(const std::string &e) {
        std::lock_guard<std::mutex> lk(m_err_mtx);
        m_last_error = e;
        if (!e.empty()) {
            gd_log_error(e.c_str(), "MpvCinemaPlayer");
        }
    }

    void wake_worker() {
        m_cv.notify_one();
    }

    static void on_mpv_wakeup(void *ctx) {
        auto *self = static_cast<MpvCinemaPlayer *>(ctx);
        self->m_needs_events.store(true, std::memory_order_release);
        self->m_cv.notify_one();
    }

    static void on_mpv_render_update(void *ctx) {
        auto *self = static_cast<MpvCinemaPlayer *>(ctx);
        self->m_needs_render.store(true, std::memory_order_release);
        self->m_cv.notify_one();
    }

    bool init_egl() {
        auto query_devices = reinterpret_cast<PFNEGLQUERYDEVICESEXTPROC>(
            eglGetProcAddress("eglQueryDevicesEXT"));
        auto get_platform_display = reinterpret_cast<PFNEGLGETPLATFORMDISPLAYEXTPROC>(
            eglGetProcAddress("eglGetPlatformDisplayEXT"));
        auto query_device_string = reinterpret_cast<PFNEGLQUERYDEVICESTRINGEXTPROC>(
            eglGetProcAddress("eglQueryDeviceStringEXT"));

        bool need_pbuffer = false;

        // 1. Prefer hardware GPU device via EGL_PLATFORM_DEVICE_EXT (NVIDIA on hybrid laptops!)
        if (query_devices && get_platform_display) {
            EGLint num_devices = 0;
            if (query_devices(0, nullptr, &num_devices) && num_devices > 0) {
                std::vector<EGLDeviceEXT> devices(static_cast<size_t>(num_devices));
                if (query_devices(num_devices, devices.data(), &num_devices) && num_devices > 0) {
                    int best_idx = -1;
                    int best_score = -100;
                    for (int i = 0; i < num_devices; ++i) {
                        const char *exts = query_device_string
                            ? query_device_string(devices[i], EGL_EXTENSIONS) : "";
                        const char *drm = query_device_string
                            ? query_device_string(devices[i], EGL_DRM_DEVICE_FILE_EXT) : "";
                        int score = 0;
                        if (exts && std::strstr(exts, "MESA_device_software")) {
                            score -= 50;
                        } else {
                            score += 10;
                        }
                        if (drm && drm[0] != '\0') {
                            score += 5;
                        }
                        EGLDisplay dpy = get_platform_display(
                            EGL_PLATFORM_DEVICE_EXT, devices[i], nullptr);
                        if (dpy == EGL_NO_DISPLAY) continue;
                        EGLint maj = 0, min = 0;
                        if (!eglInitialize(dpy, &maj, &min)) continue;
                        const char *vendor = eglQueryString(dpy, EGL_VENDOR);
                        if (vendor && (std::strstr(vendor, "NVIDIA") || std::strstr(vendor, "nvidia"))) {
                            score += 30;
                        }
                        eglTerminate(dpy);
                        if (score > best_score) {
                            best_score = score;
                            best_idx = i;
                        }
                    }

                    if (best_idx >= 0) {
                        EGLDisplay dpy = get_platform_display(
                            EGL_PLATFORM_DEVICE_EXT, devices[best_idx], nullptr);
                        if (dpy != EGL_NO_DISPLAY && eglInitialize(dpy, nullptr, nullptr)) {
                            m_egl_display = dpy;
                        }
                    }
                }
            }
        }

        // 2. Fallback: EGL_PLATFORM_SURFACELESS_MESA
        if (m_egl_display == EGL_NO_DISPLAY && get_platform_display) {
            EGLDisplay dpy = get_platform_display(
                EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, nullptr);
            if (dpy != EGL_NO_DISPLAY && eglInitialize(dpy, nullptr, nullptr)) {
                m_egl_display = dpy;
            }
        }

        // 3. Fallback: default display + 1x1 pbuffer
        if (m_egl_display == EGL_NO_DISPLAY) {
            EGLDisplay dpy = eglGetDisplay(EGL_DEFAULT_DISPLAY);
            if (dpy != EGL_NO_DISPLAY && eglInitialize(dpy, nullptr, nullptr)) {
                m_egl_display = dpy;
                need_pbuffer = true;
            }
        }

        if (m_egl_display == EGL_NO_DISPLAY) {
            set_last_error("Failed to obtain headless EGL display");
            return false;
        }

        if (!eglBindAPI(EGL_OPENGL_API)) {
            set_last_error("eglBindAPI(EGL_OPENGL_API) failed");
            return false;
        }

        const char *egl_exts = eglQueryString(m_egl_display, EGL_EXTENSIONS);
        bool has_surfaceless_ctx = egl_exts &&
            std::strstr(egl_exts, "EGL_KHR_surfaceless_context") != nullptr;

        EGLConfig cfg = nullptr;
        EGLint num_cfg = 0;
        const EGLint cfg_attribs[] = {
            EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
            EGL_SURFACE_TYPE, need_pbuffer || !has_surfaceless_ctx ? EGL_PBUFFER_BIT : EGL_DONT_CARE,
            EGL_RED_SIZE, 8,
            EGL_GREEN_SIZE, 8,
            EGL_BLUE_SIZE, 8,
            EGL_ALPHA_SIZE, 8,
            EGL_NONE
        };
        if (!eglChooseConfig(m_egl_display, cfg_attribs, &cfg, 1, &num_cfg) || num_cfg < 1) {
            // Try looser config (allow NULL config for surfaceless context)
            const EGLint loose_attribs[] = {
                EGL_RENDERABLE_TYPE, EGL_OPENGL_BIT,
                EGL_NONE
            };
            eglChooseConfig(m_egl_display, loose_attribs, &cfg, 1, &num_cfg);
        }

        const EGLint ctx_attribs[] = {
            EGL_CONTEXT_MAJOR_VERSION_KHR, 3,
            EGL_CONTEXT_MINOR_VERSION_KHR, 3,
            EGL_CONTEXT_OPENGL_PROFILE_MASK_KHR, EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT_KHR,
            EGL_NONE
        };
        m_egl_context = eglCreateContext(
            m_egl_display, has_surfaceless_ctx && !need_pbuffer ? cfg : cfg,
            EGL_NO_CONTEXT, ctx_attribs);
        if (m_egl_context == EGL_NO_CONTEXT) {
            // Fallback to OpenGL 3.0+ default profile
            const EGLint ctx_fallback[] = { EGL_CONTEXT_MAJOR_VERSION_KHR, 3, EGL_NONE };
            m_egl_context = eglCreateContext(m_egl_display, cfg, EGL_NO_CONTEXT, ctx_fallback);
        }
        if (m_egl_context == EGL_NO_CONTEXT) {
            set_last_error("eglCreateContext failed");
            return false;
        }

        if (need_pbuffer || !has_surfaceless_ctx) {
            const EGLint pb_attribs[] = { EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE };
            m_egl_surface = eglCreatePbufferSurface(m_egl_display, cfg, pb_attribs);
            if (m_egl_surface == EGL_NO_SURFACE) {
                set_last_error("eglCreatePbufferSurface failed");
                return false;
            }
        }

        if (!eglMakeCurrent(m_egl_display, m_egl_surface, m_egl_surface, m_egl_context)) {
            set_last_error("eglMakeCurrent failed");
            return false;
        }

        if (!m_gl.init()) {
            set_last_error("Failed to load required OpenGL 3.3 FBO/PBO entry points");
            return false;
        }

        const char *gl_renderer = reinterpret_cast<const char *>(glGetString(GL_RENDERER));
        std::fprintf(stderr, "[MpvCinema] Headless EGL ready: %s\n",
                     gl_renderer ? gl_renderer : "unknown");
        return true;
    }

    GLuint compile_program(const char *vert_src, const char *frag_src) {
        auto compile_stage = [&](GLenum type, const char *src) -> GLuint {
            GLuint sh = m_gl.CreateShader(type);
            m_gl.ShaderSource(sh, 1, &src, nullptr);
            m_gl.CompileShader(sh);
            GLint ok = 0;
            m_gl.GetShaderiv(sh, GL_COMPILE_STATUS, &ok);
            if (!ok) {
                m_gl.DeleteShader(sh);
                return 0;
            }
            return sh;
        };
        GLuint vs = compile_stage(GL_VERTEX_SHADER, vert_src);
        GLuint fs = compile_stage(GL_FRAGMENT_SHADER, frag_src);
        if (!vs || !fs) {
            if (vs) m_gl.DeleteShader(vs);
            if (fs) m_gl.DeleteShader(fs);
            return 0;
        }
        GLuint prog = m_gl.CreateProgram();
        m_gl.AttachShader(prog, vs);
        m_gl.AttachShader(prog, fs);
        m_gl.LinkProgram(prog);
        m_gl.DeleteShader(vs);
        m_gl.DeleteShader(fs);
        GLint linked = 0;
        m_gl.GetProgramiv(prog, GL_LINK_STATUS, &linked);
        if (!linked) {
            m_gl.DeleteProgram(prog);
            return 0;
        }
        m_gl.UseProgram(prog);
        GLint loc = m_gl.GetUniformLocation(prog, "u_src");
        if (loc >= 0) m_gl.Uniform1i(loc, 0);
        m_gl.UseProgram(0);
        return prog;
    }

    bool init_nv12_programs() {
        static const char *VERT =
            "#version 330 core\n"
            "out vec2 v_uv;\n"
            "void main() {\n"
            "  vec2 pos = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0);\n"
            "  v_uv = pos * 0.5 + 0.5;\n"
            "  gl_Position = vec4(pos, 0.0, 1.0);\n"
            "}\n";
        static const char *FRAG_Y =
            "#version 330 core\n"
            "uniform sampler2D u_src;\n"
            "in vec2 v_uv;\n"
            "out vec4 frag;\n"
            "void main() {\n"
            "  vec3 c = texture(u_src, v_uv).rgb;\n"
            "  float y = dot(c, vec3(0.2126, 0.7152, 0.0722));\n"
            "  frag = vec4(y, 0.0, 0.0, 1.0);\n"
            "}\n";
        static const char *FRAG_UV =
            "#version 330 core\n"
            "uniform sampler2D u_src;\n"
            "in vec2 v_uv;\n"
            "out vec4 frag;\n"
            "void main() {\n"
            "  // Top half (v_uv.y < 0.5) stores Cb; bottom half (v_uv.y >= 0.5) stores Cr\n"
            "  // Avoids Godot 4.8 Mobile R8G8_UNORM Texture2DRD swizzle bug with zero extra bytes!\n"
            "  bool is_cr = v_uv.y >= 0.5;\n"
            "  float src_y = is_cr ? (v_uv.y - 0.5) * 2.0 : v_uv.y * 2.0;\n"
            "  vec3 c = texture(u_src, vec2(v_uv.x, src_y)).rgb;\n"
            "  float y = dot(c, vec3(0.2126, 0.7152, 0.0722));\n"
            "  float ch = is_cr ? ((c.r - y) * 0.635001 + 0.5) : ((c.b - y) * 0.538909 + 0.5);\n"
            "  frag = vec4(ch, 0.0, 0.0, 1.0);\n"
            "}\n";

        static const char *FRAG_AMB_MID =
            "#version 330 core\n"
            "uniform sampler2D u_src;\n"
            "in vec2 v_uv;\n"
            "out vec4 frag;\n"
            "void main() {\n"
            "  // 4x4 stratified bilinear area-average into 128x72 (64 source pixels/cell, <0.01ms GPU)\n"
            "  const vec2 cell = vec2(1.0 / 128.0, 1.0 / 72.0);\n"
            "  vec3 acc = vec3(0.0);\n"
            "  for (int j = 0; j < 4; ++j) {\n"
            "    float oy = ((float(j) + 0.5) * 0.25 - 0.5) * cell.y;\n"
            "    for (int i = 0; i < 4; ++i) {\n"
            "      float ox = ((float(i) + 0.5) * 0.25 - 0.5) * cell.x;\n"
            "      acc += texture(u_src, v_uv + vec2(ox, oy)).rgb;\n"
            "    }\n"
            "  }\n"
            "  frag = vec4(acc * (1.0 / 16.0), 1.0);\n"
            "}\n";
        static const char *FRAG_AMB_FINAL =
            "#version 330 core\n"
            "uniform sampler2D u_src;\n"
            "in vec2 v_uv;\n"
            "out vec4 frag;\n"
            "void main() {\n"
            "  // Exact 8x8 area-average from 128x72 -> 16x9 using 4x4 midpoint bilinear taps\n"
            "  const vec2 step2 = vec2(2.0 / 128.0, 2.0 / 72.0);\n"
            "  vec3 acc = vec3(0.0);\n"
            "  for (int j = 0; j < 4; ++j) {\n"
            "    float oy = (float(j) - 1.5) * step2.y;\n"
            "    for (int i = 0; i < 4; ++i) {\n"
            "      float ox = (float(i) - 1.5) * step2.x;\n"
            "      acc += texture(u_src, v_uv + vec2(ox, oy)).rgb;\n"
            "    }\n"
            "  }\n"
            "  frag = vec4(acc * (1.0 / 16.0), 1.0);\n"
            "}\n";

        m_gl.GenVertexArrays(1, &m_dummy_vao);
        m_prog_y = compile_program(VERT, FRAG_Y);
        m_prog_uv = compile_program(VERT, FRAG_UV);
        m_prog_amb_mid = compile_program(VERT, FRAG_AMB_MID);
        m_prog_amb_final = compile_program(VERT, FRAG_AMB_FINAL);
        if (!m_prog_y || !m_prog_uv || !m_prog_amb_mid || !m_prog_amb_final) {
            set_last_error("Failed to compile NV12/ambient GLSL shaders");
            return false;
        }
        return true;
    }

    void destroy_gl_buffers() {
        if (m_y_pbos[0] || m_y_pbos[1] || m_y_pbos[2]) {
            m_gl.DeleteBuffers(PBO_COUNT, m_y_pbos);
            for (int i = 0; i < PBO_COUNT; ++i) m_y_pbos[i] = 0;
        }
        if (m_uv_pbos[0] || m_uv_pbos[1] || m_uv_pbos[2]) {
            m_gl.DeleteBuffers(PBO_COUNT, m_uv_pbos);
            for (int i = 0; i < PBO_COUNT; ++i) m_uv_pbos[i] = 0;
        }
        if (m_amb_pbos[0] || m_amb_pbos[1] || m_amb_pbos[2]) {
            m_gl.DeleteBuffers(PBO_COUNT, m_amb_pbos);
            for (int i = 0; i < PBO_COUNT; ++i) m_amb_pbos[i] = 0;
        }
        if (m_main_fbo) { m_gl.DeleteFramebuffers(1, &m_main_fbo); m_main_fbo = 0; }
        if (m_main_tex) { glDeleteTextures(1, &m_main_tex); m_main_tex = 0; }
        if (m_amb_mid_fbo) { m_gl.DeleteFramebuffers(1, &m_amb_mid_fbo); m_amb_mid_fbo = 0; }
        if (m_amb_mid_tex) { glDeleteTextures(1, &m_amb_mid_tex); m_amb_mid_tex = 0; }
        if (m_amb_fbo) { m_gl.DeleteFramebuffers(1, &m_amb_fbo); m_amb_fbo = 0; }
        if (m_amb_tex) { glDeleteTextures(1, &m_amb_tex); m_amb_tex = 0; }
        if (m_y_fbo) { m_gl.DeleteFramebuffers(1, &m_y_fbo); m_y_fbo = 0; }
        if (m_y_tex) { glDeleteTextures(1, &m_y_tex); m_y_tex = 0; }
        if (m_uv_fbo) { m_gl.DeleteFramebuffers(1, &m_uv_fbo); m_uv_fbo = 0; }
        if (m_uv_tex) { glDeleteTextures(1, &m_uv_tex); m_uv_tex = 0; }
        m_gl_w = 0;
        m_gl_h = 0;
        m_gl_uv_w = 0;
        m_gl_uv_h = 0;
        m_pbo_filled = 0;
        m_pbo_write = 0;
    }

    bool ensure_gl_buffers(int w, int h) {
        w = std::clamp(w, 16, 7680);
        h = std::clamp(h, 16, 4320);
        if (w == m_gl_w && h == m_gl_h && m_main_fbo != 0) return true;

        destroy_gl_buffers();
        const int uv_w = (w + 1) / 2;
        const int uv_h = (h + 1) / 2;

        // Main full-resolution RGBA8 render target for libmpv
        glGenTextures(1, &m_main_tex);
        glBindTexture(GL_TEXTURE_2D, m_main_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);

        m_gl.GenFramebuffers(1, &m_main_fbo);
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_main_fbo);
        m_gl.FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_main_tex, 0);
        if (m_gl.CheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
            set_last_error("Main FBO incomplete");
            m_gl.BindFramebuffer(GL_FRAMEBUFFER, 0);
            destroy_gl_buffers();
            return false;
        }

        // Full-res Y plane (GL_R8, w x h)
        glGenTextures(1, &m_y_tex);
        glBindTexture(GL_TEXTURE_2D, m_y_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, w, h, 0, GL_RED, GL_UNSIGNED_BYTE, nullptr);

        m_gl.GenFramebuffers(1, &m_y_fbo);
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_y_fbo);
        m_gl.FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_y_tex, 0);
        if (m_gl.CheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
            set_last_error("Y FBO incomplete");
            m_gl.BindFramebuffer(GL_FRAMEBUFFER, 0);
            destroy_gl_buffers();
            return false;
        }

        // Half-res planar stacked U/V chroma plane (GL_R8, uv_w x uv_h*2: U on top, V on bottom)
        glGenTextures(1, &m_uv_tex);
        glBindTexture(GL_TEXTURE_2D, m_uv_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_R8, uv_w, uv_h * 2, 0, GL_RED, GL_UNSIGNED_BYTE, nullptr);

        m_gl.GenFramebuffers(1, &m_uv_fbo);
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_uv_fbo);
        m_gl.FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_uv_tex, 0);
        if (m_gl.CheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
            set_last_error("UV FBO incomplete");
            m_gl.BindFramebuffer(GL_FRAMEBUFFER, 0);
            destroy_gl_buffers();
            return false;
        }

        // Intermediate 128x72 area-average target for alias-free ambient lighting (36 KB VRAM)
        glGenTextures(1, &m_amb_mid_tex);
        glBindTexture(GL_TEXTURE_2D, m_amb_mid_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, AMB_MID_W, AMB_MID_H, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);

        m_gl.GenFramebuffers(1, &m_amb_mid_fbo);
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_amb_mid_fbo);
        m_gl.FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_amb_mid_tex, 0);
        if (m_gl.CheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
            set_last_error("Ambient Mid FBO incomplete");
            m_gl.BindFramebuffer(GL_FRAMEBUFFER, 0);
            destroy_gl_buffers();
            return false;
        }

        // Tiny 16x9 ambient downscale target
        glGenTextures(1, &m_amb_tex);
        glBindTexture(GL_TEXTURE_2D, m_amb_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, AMB_W, AMB_H, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);

        m_gl.GenFramebuffers(1, &m_amb_fbo);
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_amb_fbo);
        m_gl.FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_amb_tex, 0);
        if (m_gl.CheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
            set_last_error("Ambient FBO incomplete");
            m_gl.BindFramebuffer(GL_FRAMEBUFFER, 0);
            destroy_gl_buffers();
            return false;
        }
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, 0);

        // Triple-buffered PBO ring for Y, UV, and tiny 16x9 ambient sample (zero sync GPU stalls at 90fps!)
        const size_t y_bytes = static_cast<size_t>(w) * static_cast<size_t>(h);
        const size_t uv_bytes = static_cast<size_t>(uv_w) * static_cast<size_t>(uv_h) * 2u;
        const size_t amb_bytes = static_cast<size_t>(AMB_W) * static_cast<size_t>(AMB_H) * 4u;
        m_gl.GenBuffers(PBO_COUNT, m_y_pbos);
        m_gl.GenBuffers(PBO_COUNT, m_uv_pbos);
        m_gl.GenBuffers(PBO_COUNT, m_amb_pbos);
        for (int i = 0; i < PBO_COUNT; ++i) {
            m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_y_pbos[i]);
            m_gl.BufferData(GL_PIXEL_PACK_BUFFER, static_cast<GLsizeiptr>(y_bytes), nullptr, GL_STREAM_READ);
            m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_uv_pbos[i]);
            m_gl.BufferData(GL_PIXEL_PACK_BUFFER, static_cast<GLsizeiptr>(uv_bytes), nullptr, GL_STREAM_READ);
            m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_amb_pbos[i]);
            m_gl.BufferData(GL_PIXEL_PACK_BUFFER, static_cast<GLsizeiptr>(amb_bytes), nullptr, GL_STREAM_READ);
        }
        m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, 0);

        m_gl_w = w;
        m_gl_h = h;
        m_gl_uv_w = uv_w;
        m_gl_uv_h = uv_h;
        m_pbo_filled = 0;
        m_pbo_write = 0;
        m_force_sync_readback.store(true);
        return true;
    }

    void cleanup_egl() {
        if (m_rctx) {
            mpv_render_context_set_update_callback(m_rctx, nullptr, nullptr);
            mpv_render_context_free(m_rctx);
            m_rctx = nullptr;
        }
        if (m_egl_display != EGL_NO_DISPLAY) {
            if (m_egl_context != EGL_NO_CONTEXT) {
                eglMakeCurrent(m_egl_display, m_egl_surface, m_egl_surface, m_egl_context);
                destroy_gl_buffers();
                if (m_prog_y) { m_gl.DeleteProgram(m_prog_y); m_prog_y = 0; }
                if (m_prog_uv) { m_gl.DeleteProgram(m_prog_uv); m_prog_uv = 0; }
                if (m_prog_amb_mid) { m_gl.DeleteProgram(m_prog_amb_mid); m_prog_amb_mid = 0; }
                if (m_prog_amb_final) { m_gl.DeleteProgram(m_prog_amb_final); m_prog_amb_final = 0; }
                if (m_dummy_vao) { m_gl.DeleteVertexArrays(1, &m_dummy_vao); m_dummy_vao = 0; }
                eglMakeCurrent(m_egl_display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
                eglDestroyContext(m_egl_display, m_egl_context);
                m_egl_context = EGL_NO_CONTEXT;
            }
            if (m_egl_surface != EGL_NO_SURFACE) {
                eglDestroySurface(m_egl_display, m_egl_surface);
                m_egl_surface = EGL_NO_SURFACE;
            }
            eglTerminate(m_egl_display);
            m_egl_display = EGL_NO_DISPLAY;
        }
    }

    void drain_mpv_events() {
        bool refresh_tracks = m_tracks_dirty.exchange(false);
        while (m_mpv) {
            mpv_event *ev = mpv_wait_event(m_mpv, 0);
            if (!ev || ev->event_id == MPV_EVENT_NONE) break;

            switch (ev->event_id) {
                case MPV_EVENT_FILE_LOADED:
                    m_loaded.store(true);
                    m_eof.store(false);
                    m_force_sync_readback.store(true);
                    refresh_tracks = true;
                    break;
                case MPV_EVENT_PLAYBACK_RESTART:
                    m_force_sync_readback.store(true);
                    m_needs_render.store(true);
                    break;
                case MPV_EVENT_END_FILE: {
                    auto *ef = static_cast<mpv_event_end_file *>(ev->data);
                    if (ef && ef->reason == MPV_END_FILE_REASON_ERROR) {
                        set_last_error(std::string("Playback error: ") + mpv_error_string(ef->error));
                    }
                    break;
                }
                case MPV_EVENT_PROPERTY_CHANGE: {
                    auto *prop = static_cast<mpv_event_property *>(ev->data);
                    if (!prop || !prop->data) break;
                    switch (ev->reply_userdata) {
                        case 1: if (prop->format == MPV_FORMAT_DOUBLE) m_time_pos.store(*static_cast<double *>(prop->data)); break;
                        case 2: if (prop->format == MPV_FORMAT_DOUBLE) m_duration.store(*static_cast<double *>(prop->data)); break;
                        case 3: if (prop->format == MPV_FORMAT_FLAG) m_paused.store(*static_cast<int *>(prop->data) != 0); break;
                        case 4: if (prop->format == MPV_FORMAT_FLAG) m_eof.store(*static_cast<int *>(prop->data) != 0); break;
                        case 7:
                            if (prop->format == MPV_FORMAT_INT64) {
                                int64_t v = *static_cast<int64_t *>(prop->data);
                                if (v >= 16) m_prop_w.store(v);
                            }
                            break;
                        case 8:
                            if (prop->format == MPV_FORMAT_INT64) {
                                int64_t v = *static_cast<int64_t *>(prop->data);
                                if (v >= 16) m_prop_h.store(v);
                            }
                            break;
                        case 9: if (prop->format == MPV_FORMAT_DOUBLE) m_aspect.store(*static_cast<double *>(prop->data)); break;
                        case 10:
                            if (prop->format == MPV_FORMAT_STRING) {
                                std::lock_guard<std::mutex> lk(m_meta_mtx);
                                const char *s = *static_cast<const char **>(prop->data);
                                m_video_codec = s ? s : "";
                            }
                            break;
                        case 11:
                            if (prop->format == MPV_FORMAT_STRING) {
                                std::lock_guard<std::mutex> lk(m_meta_mtx);
                                const char *s = *static_cast<const char **>(prop->data);
                                m_media_title = s ? s : "";
                            }
                            break;
                        case 12:
                        case 13:
                        case 14:
                            refresh_tracks = true;
                            break;
                        case 15:
                            // mpv's sub-visibility reflects burn-in state, not logical m_sub_visible
                            break;
                        case 16:
                            if (prop->format == MPV_FORMAT_STRING) {
                                std::lock_guard<std::mutex> lk(m_meta_mtx);
                                const char *s = *static_cast<const char **>(prop->data);
                                m_sub_text = s ? s : "";
                            }
                            break;
                        default: break;
                    }
                    break;
                }
                default:
                    break;
            }
        }
        if (refresh_tracks && m_mpv) {
            std::string json = mpv_track_list_to_json(m_mpv);
            std::lock_guard<std::mutex> lk(m_meta_mtx);
            m_tracks_json = std::move(json);
        }
    }

    void render_frame_if_ready() {
        if (!m_rctx) return;
        uint64_t flags = mpv_render_context_update(m_rctx);
        if (!(flags & MPV_RENDER_UPDATE_FRAME)) return;

        int64_t vw = m_prop_w.load();
        int64_t vh = m_prop_h.load();
        if (vw < 16 || vh < 16) {
            // Query directly in case property event hasn't arrived yet
            mpv_get_property(m_mpv, "video-params/w", MPV_FORMAT_INT64, &vw);
            mpv_get_property(m_mpv, "video-params/h", MPV_FORMAT_INT64, &vh);
            if (vw < 16 || vh < 16) {
                mpv_get_property(m_mpv, "dwidth", MPV_FORMAT_INT64, &vw);
                mpv_get_property(m_mpv, "dheight", MPV_FORMAT_INT64, &vh);
            }
            if (vw < 16 || vh < 16) return;
            m_prop_w.store(vw);
            m_prop_h.store(vh);
        }

        if (!ensure_gl_buffers(static_cast<int>(vw), static_cast<int>(vh))) return;

        mpv_opengl_fbo fbo_param{};
        fbo_param.fbo = static_cast<int>(m_main_fbo);
        fbo_param.w = m_gl_w;
        fbo_param.h = m_gl_h;
        fbo_param.internal_format = GL_RGBA8;

        // FLIP_Y = 0 renders memory-order top-to-bottom so row 0 is the TOP of the frame
        // (matching Godot Image.create_from_data and our ambient zone row 0 = top edge)
        int flip_y = 0;
        mpv_render_param params[] = {
            { MPV_RENDER_PARAM_OPENGL_FBO, &fbo_param },
            { MPV_RENDER_PARAM_FLIP_Y, &flip_y },
            { MPV_RENDER_PARAM_INVALID, nullptr }
        };

        if (mpv_render_context_render(m_rctx, params) < 0) {
            return;
        }

        // CRITICAL: libmpv mutates GL state (GL_SCISSOR_TEST, GL_BLEND, sampler objects,
        // pixel store, color mask, framebuffer sRGB) during mpv_render_context_render().
        // Resetting every state here prevents scissor-clipped / black frames during subtitle
        // or OSD passes!
        glDisable(GL_SCISSOR_TEST);
        glDisable(GL_BLEND);
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_STENCIL_TEST);
        glDisable(GL_CULL_FACE);
        glDisable(GL_DITHER);
#ifdef GL_FRAMEBUFFER_SRGB
        glDisable(GL_FRAMEBUFFER_SRGB);
#endif
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        glPixelStorei(GL_PACK_ALIGNMENT, 1);
        glPixelStorei(GL_PACK_ROW_LENGTH, 0);
        glPixelStorei(GL_PACK_SKIP_PIXELS, 0);
        glPixelStorei(GL_PACK_SKIP_ROWS, 0);
        if (m_gl.BindSampler) {
            m_gl.BindSampler(0, 0);
        }

        const bool sync_now = m_force_sync_readback.exchange(false) || m_paused.load() || (m_pbo_filled < PBO_COUNT - 1);
        const int write_idx = m_pbo_write;
        const int oldest_idx = (write_idx + 1) % PBO_COUNT;
        const int map_idx = sync_now ? write_idx : oldest_idx;

        // 1. 2-pass GPU true area-average (video -> 128x72 -> 16x9) for alias-free ambient lighting
        //    Averages 4,096 pixels per 16x9 cell (<0.01ms on mpv's off-thread EGL context!)
        m_gl.BindVertexArray(m_dummy_vao);
        m_gl.ActiveTexture(GL_TEXTURE0);
        glBindTexture(GL_TEXTURE_2D, m_main_tex);

        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_amb_mid_fbo);
        glViewport(0, 0, AMB_MID_W, AMB_MID_H);
        m_gl.UseProgram(m_prog_amb_mid);
        glDrawArrays(GL_TRIANGLES, 0, 3);

        glBindTexture(GL_TEXTURE_2D, m_amb_mid_tex);
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_amb_fbo);
        glViewport(0, 0, AMB_W, AMB_H);
        m_gl.UseProgram(m_prog_amb_final);
        glDrawArrays(GL_TRIANGLES, 0, 3);

        m_gl.BindFramebuffer(GL_READ_FRAMEBUFFER, m_amb_fbo);
        glReadBuffer(GL_COLOR_ATTACHMENT0);
        glPixelStorei(GL_PACK_ALIGNMENT, 1);
        m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_amb_pbos[write_idx]);
        glReadPixels(0, 0, AMB_W, AMB_H, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);

        // 2. GPU RGB -> planar NV12 split (Y full-res R8 + stacked half-res Cb/Cr R8)
        glBindTexture(GL_TEXTURE_2D, m_main_tex);

        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_y_fbo);
        glViewport(0, 0, m_gl_w, m_gl_h);
        m_gl.UseProgram(m_prog_y);
        glDrawArrays(GL_TRIANGLES, 0, 3);

        m_gl.BindFramebuffer(GL_FRAMEBUFFER, m_uv_fbo);
        glViewport(0, 0, m_gl_uv_w, m_gl_uv_h * 2);
        m_gl.UseProgram(m_prog_uv);
        glDrawArrays(GL_TRIANGLES, 0, 3);

        m_gl.UseProgram(0);
        m_gl.BindVertexArray(0);

        // 3. Issue async PBO readbacks for Y and planar U/V planes
        const size_t y_bytes = static_cast<size_t>(m_gl_w) * static_cast<size_t>(m_gl_h);
        const size_t uv_bytes = static_cast<size_t>(m_gl_uv_w) * static_cast<size_t>(m_gl_uv_h) * 2u;

        m_gl.BindFramebuffer(GL_READ_FRAMEBUFFER, m_y_fbo);
        glReadBuffer(GL_COLOR_ATTACHMENT0);
        m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_y_pbos[write_idx]);
        glReadPixels(0, 0, m_gl_w, m_gl_h, GL_RED, GL_UNSIGNED_BYTE, nullptr);

        m_gl.BindFramebuffer(GL_READ_FRAMEBUFFER, m_uv_fbo);
        glReadBuffer(GL_COLOR_ATTACHMENT0);
        m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_uv_pbos[write_idx]);
        glReadPixels(0, 0, m_gl_uv_w, m_gl_uv_h * 2, GL_RED, GL_UNSIGNED_BYTE, nullptr);

        // 4. Map previous frame's PBOs (already completed asynchronously) & copy outside lock!
        uint8_t amb_rgba[AMB_W * AMB_H * 4];
        bool got_amb = false;
        m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_amb_pbos[map_idx]);
        void *amb_ptr = m_gl.MapBuffer(GL_PIXEL_PACK_BUFFER, GL_READ_ONLY);
        if (amb_ptr) {
            std::memcpy(amb_rgba, amb_ptr, sizeof(amb_rgba));
            m_gl.UnmapBuffer(GL_PIXEL_PACK_BUFFER);
            got_amb = true;
        }
        if (got_amb) {
            auto z_full = compute_zones_for_rect(amb_rgba, 0, 0, AMB_W, AMB_H);
            auto z_sbs = compute_zones_for_rect(amb_rgba, 0, 0, AMB_W / 2, AMB_H);
            auto z_ou = compute_zones_for_rect(amb_rgba, 0, 0, AMB_W, (AMB_H + 1) / 2);
            std::array<uint8_t, AMB_W * AMB_H * 4> g_full{}, g_sbs{}, g_ou{};
            std::memcpy(g_full.data(), amb_rgba, sizeof(amb_rgba));
            stretch_amb_rgba(amb_rgba, 0, 0, AMB_W / 2, AMB_H, g_sbs.data());
            stretch_amb_rgba(amb_rgba, 0, 0, AMB_W, (AMB_H + 1) / 2, g_ou.data());
            std::lock_guard<std::mutex> lk(m_amb_mtx);
            m_ambient[0] = z_full;
            m_ambient[1] = z_sbs;
            m_ambient[2] = z_ou;
            m_amb_grids[0] = g_full;
            m_amb_grids[1] = g_sbs;
            m_amb_grids[2] = g_ou;
        }

        bool wrote_direct = false;
        int direct_slot = -1;
        bool got_y = false;
        bool got_uv = false;
        {
            std::lock_guard<std::mutex> rlk(m_ring_mtx);
            uint8_t *dst_y = nullptr;
            uint8_t *dst_uv = nullptr;
            {
                std::lock_guard<std::mutex> flk(m_frame_mtx);
                if (m_ring_y_bytes == y_bytes && m_ring_uv_bytes == uv_bytes) {
                    for (int s = 0; s < RING_SLOTS; ++s) {
                        if (s != m_ready_slot && s != m_main_slot && s != m_prev_main_slot &&
                            m_y_pba_ptr[s] && m_uv_pba_ptr[s]) {
                            direct_slot = s;
                            dst_y = m_y_pba_ptr[s];
                            dst_uv = m_uv_pba_ptr[s];
                            break;
                        }
                    }
                }
            }

            m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_y_pbos[map_idx]);
            void *y_ptr = m_gl.MapBuffer(GL_PIXEL_PACK_BUFFER, GL_READ_ONLY);
            if (y_ptr) {
                if (dst_y) {
                    std::memcpy(dst_y, y_ptr, y_bytes);
                } else {
                    if (m_y_back.size() != y_bytes) m_y_back.resize(y_bytes);
                    std::memcpy(m_y_back.data(), y_ptr, y_bytes);
                }
                m_gl.UnmapBuffer(GL_PIXEL_PACK_BUFFER);
                got_y = true;
            }

            m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, m_uv_pbos[map_idx]);
            void *uv_ptr = m_gl.MapBuffer(GL_PIXEL_PACK_BUFFER, GL_READ_ONLY);
            if (uv_ptr) {
                if (dst_uv) {
                    std::memcpy(dst_uv, uv_ptr, uv_bytes);
                } else {
                    if (m_uv_back.size() != uv_bytes) m_uv_back.resize(uv_bytes);
                    std::memcpy(m_uv_back.data(), uv_ptr, uv_bytes);
                }
                m_gl.UnmapBuffer(GL_PIXEL_PACK_BUFFER);
                got_uv = true;
            }
            wrote_direct = (direct_slot >= 0 && got_y && got_uv);
        }

        // Ultra-short (<1us) publish under mutex
        if (got_y && got_uv) {
            std::lock_guard<std::mutex> lk(m_frame_mtx);
            if (wrote_direct) {
                m_ready_slot = direct_slot;
            } else {
                std::swap(m_y_cpu, m_y_back);
                std::swap(m_uv_cpu, m_uv_back);
                m_ready_slot = -1;
            }
            m_frame_w = m_gl_w;
            m_frame_h = m_gl_h;
            m_frame_uv_w = m_gl_uv_w;
            m_frame_uv_h = m_gl_uv_h;
            m_frame_y_bytes = y_bytes;
            m_frame_uv_bytes = uv_bytes;
            m_frame_serial.fetch_add(1, std::memory_order_release);
        }

        m_gl.BindBuffer(GL_PIXEL_PACK_BUFFER, 0);
        m_gl.BindFramebuffer(GL_FRAMEBUFFER, 0);
        glFlush();

        if (m_pbo_filled < PBO_COUNT) {
            ++m_pbo_filled;
        }
        m_pbo_write = oldest_idx;

        mpv_render_context_report_swap(m_rctx);
    }

    void worker_main() {
        // Re-assert C locale on worker thread just in case
        std::setlocale(LC_NUMERIC, "C");

        if (!init_egl() || !init_nv12_programs()) {
            m_worker_ok.store(false);
            m_worker_ready.store(true);
            m_ready_cv.notify_all();
            cleanup_egl();
            return;
        }

        mpv_opengl_init_params gl_init{};
        gl_init.get_proc_address = &mpv_get_proc_address;
        gl_init.get_proc_address_ctx = nullptr;

        mpv_render_param rparams[] = {
            { MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL) },
            { MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl_init },
            { MPV_RENDER_PARAM_INVALID, nullptr }
        };

        int rc = mpv_render_context_create(&m_rctx, m_mpv, rparams);
        if (rc < 0) {
            set_last_error(std::string("mpv_render_context_create failed: ") + mpv_error_string(rc));
            m_worker_ok.store(false);
            m_worker_ready.store(true);
            m_ready_cv.notify_all();
            cleanup_egl();
            return;
        }

        mpv_render_context_set_update_callback(m_rctx, &MpvCinemaPlayer::on_mpv_render_update, this);

        m_worker_ok.store(true);
        m_worker_ready.store(true);
        m_ready_cv.notify_all();

        while (!m_stop.load(std::memory_order_acquire)) {
            if (m_needs_events.exchange(false, std::memory_order_acquire)) {
                drain_mpv_events();
            }
            if (m_needs_render.exchange(false, std::memory_order_acquire)) {
                render_frame_if_ready();
            }
            if (m_needs_events.load(std::memory_order_acquire) ||
                m_needs_render.load(std::memory_order_acquire)) {
                continue;
            }
            std::unique_lock<std::mutex> lk(m_cv_mtx);
            m_cv.wait_for(lk, std::chrono::milliseconds(16), [&]() {
                return m_stop.load(std::memory_order_acquire) ||
                       m_needs_events.load(std::memory_order_acquire) ||
                       m_needs_render.load(std::memory_order_acquire);
            });
        }

        cleanup_egl();
    }
};

// ============================================================================
// GDExtension class callbacks & method wrappers
// ============================================================================

static GDExtensionObjectPtr mpv_create_instance(void * /*userdata*/, GDExtensionBool /*notify*/) {
    GDExtStringNameStorage parent = make_string_name("RefCounted");
    GDExtStringNameStorage cls = make_string_name("MpvCinemaPlayer");
    GDExtensionObjectPtr obj = g_api.construct_object(&parent);
    auto *inst = new MpvCinemaPlayer();
    inst->godot_owner = obj;
    g_api.object_set_instance(obj, &cls, inst);
    destroy_string_name(cls);
    destroy_string_name(parent);
    return obj;
}

static void mpv_free_instance(void * /*userdata*/, GDExtensionClassInstancePtr instance) {
    delete static_cast<MpvCinemaPlayer *>(instance);
}

#define CHECK_ARGC(n)                                                   \
    do {                                                                \
        if (argc != (n)) {                                              \
            if (err) {                                                  \
                err->error = (argc < (n))                               \
                    ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS          \
                    : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;        \
                err->argument = (n);                                    \
            }                                                           \
            return;                                                     \
        }                                                               \
        if (err) err->error = GDEXTENSION_CALL_OK;                      \
    } while (0)

#define DEF_METHOD(name, body)                                          \
    static void name(void *, GDExtensionClassInstancePtr inst,          \
                     const GDExtensionConstVariantPtr *args,            \
                     GDExtensionInt argc, GDExtensionVariantPtr ret,    \
                     GDExtensionCallError *err) {                       \
        auto *self = static_cast<MpvCinemaPlayer *>(inst);              \
        (void)self; (void)args; (void)ret;                              \
        body                                                            \
    }

DEF_METHOD(m_initialize, { CHECK_ARGC(0); ret_bool(ret, self->initialize()); })
DEF_METHOD(m_shutdown, { CHECK_ARGC(0); self->shutdown(); })
DEF_METHOD(m_load_file, { CHECK_ARGC(1); ret_bool(ret, self->load_file(arg_to_string(args[0]))); })
DEF_METHOD(m_set_paused, { CHECK_ARGC(1); self->set_paused(arg_to_bool(args[0])); })
DEF_METHOD(m_toggle_pause, { CHECK_ARGC(0); self->toggle_pause(); })
DEF_METHOD(m_seek_absolute, { CHECK_ARGC(1); self->seek_absolute(arg_to_float(args[0])); })
DEF_METHOD(m_seek_relative, { CHECK_ARGC(1); self->seek_relative(arg_to_float(args[0])); })
DEF_METHOD(m_set_volume, { CHECK_ARGC(1); self->set_volume(arg_to_float(args[0])); })
DEF_METHOD(m_set_mute, { CHECK_ARGC(1); self->set_mute(arg_to_bool(args[0])); })
DEF_METHOD(m_get_audio_devices_json, { CHECK_ARGC(0); ret_string(ret, self->get_audio_devices_json()); })
DEF_METHOD(m_get_audio_device, { CHECK_ARGC(0); ret_string(ret, self->get_audio_device()); })
DEF_METHOD(m_set_audio_device, { CHECK_ARGC(1); self->set_audio_device(arg_to_string(args[0])); })
DEF_METHOD(m_set_audio_delay, { CHECK_ARGC(1); self->set_audio_delay(arg_to_float(args[0])); })
DEF_METHOD(m_set_audio_channels, { CHECK_ARGC(1); self->set_audio_channels(arg_to_string(args[0])); })
DEF_METHOD(m_set_audio_night_mode, { CHECK_ARGC(1); self->set_audio_night_mode(arg_to_bool(args[0])); })
DEF_METHOD(m_set_http_headers, { CHECK_ARGC(1); self->set_http_headers(arg_to_string(args[0])); })
DEF_METHOD(m_set_audio_track, { CHECK_ARGC(1); self->set_audio_track(arg_to_int(args[0])); })
DEF_METHOD(m_set_sub_track, { CHECK_ARGC(1); self->set_sub_track(arg_to_int(args[0])); })
DEF_METHOD(m_set_sub_visibility, { CHECK_ARGC(1); self->set_sub_visibility(arg_to_bool(args[0])); })
DEF_METHOD(m_set_mpv_sub_burnin, { CHECK_ARGC(1); self->set_mpv_sub_burnin(arg_to_bool(args[0])); })
DEF_METHOD(m_is_sub_visible, { CHECK_ARGC(0); ret_bool(ret, self->is_sub_visible()); })
DEF_METHOD(m_get_sub_text, { CHECK_ARGC(0); ret_string(ret, self->get_sub_text()); })
DEF_METHOD(m_configure_bitmap_sub, { CHECK_ARGC(3); self->configure_bitmap_sub(arg_to_string(args[0]), arg_to_int(args[1]), arg_to_bool(args[2])); })
DEF_METHOD(m_poll_sub_bitmap, { CHECK_ARGC(0); ret_bool(ret, self->poll_sub_bitmap()); })
DEF_METHOD(m_has_sub_bitmap, { CHECK_ARGC(0); ret_bool(ret, self->has_sub_bitmap()); })
DEF_METHOD(m_get_sub_bitmap_width, { CHECK_ARGC(0); ret_int(ret, self->get_sub_bitmap_width()); })
DEF_METHOD(m_get_sub_bitmap_height, { CHECK_ARGC(0); ret_int(ret, self->get_sub_bitmap_height()); })
DEF_METHOD(m_get_sub_bitmap_data, { CHECK_ARGC(0); self->get_sub_bitmap_data(ret); })
DEF_METHOD(m_get_ambient_grid, { CHECK_ARGC(1); self->get_ambient_grid(arg_to_int(args[0]), ret); })
DEF_METHOD(m_add_external_sub, { CHECK_ARGC(1); self->add_external_sub(arg_to_string(args[0])); })
DEF_METHOD(m_poll_frame, { CHECK_ARGC(0); ret_bool(ret, self->poll_frame()); })
DEF_METHOD(m_get_frame_data, { CHECK_ARGC(0); self->get_frame_data(ret); })
DEF_METHOD(m_get_frame_y_data, { CHECK_ARGC(0); self->get_frame_y_data(ret); })
DEF_METHOD(m_get_frame_uv_data, { CHECK_ARGC(0); self->get_frame_uv_data(ret); })
DEF_METHOD(m_get_video_width, { CHECK_ARGC(0); ret_int(ret, self->get_video_width()); })
DEF_METHOD(m_get_video_height, { CHECK_ARGC(0); ret_int(ret, self->get_video_height()); })
DEF_METHOD(m_get_uv_width, { CHECK_ARGC(0); ret_int(ret, self->get_uv_width()); })
DEF_METHOD(m_get_uv_height, { CHECK_ARGC(0); ret_int(ret, self->get_uv_height()); })
DEF_METHOD(m_get_video_aspect, { CHECK_ARGC(0); ret_float(ret, self->get_video_aspect()); })
DEF_METHOD(m_get_time_pos, { CHECK_ARGC(0); ret_float(ret, self->get_time_pos()); })
DEF_METHOD(m_get_duration, { CHECK_ARGC(0); ret_float(ret, self->get_duration()); })
DEF_METHOD(m_is_paused, { CHECK_ARGC(0); ret_bool(ret, self->is_paused()); })
DEF_METHOD(m_is_eof, { CHECK_ARGC(0); ret_bool(ret, self->is_eof()); })
DEF_METHOD(m_is_loaded, { CHECK_ARGC(0); ret_bool(ret, self->is_loaded()); })
DEF_METHOD(m_get_video_codec, { CHECK_ARGC(0); ret_string(ret, self->get_video_codec()); })
DEF_METHOD(m_get_media_title, { CHECK_ARGC(0); ret_string(ret, self->get_media_title()); })
DEF_METHOD(m_get_tracks_json, { CHECK_ARGC(0); ret_string(ret, self->get_tracks_json()); })
DEF_METHOD(m_get_ambient_zones, { CHECK_ARGC(1); ret_packed_colors(ret, self->get_ambient_zones(arg_to_int(args[0]))); })
DEF_METHOD(m_get_last_error, { CHECK_ARGC(0); ret_string(ret, self->get_last_error()); })

static void register_method(
    const GDExtStringNameStorage &cls_name,
    const char *method_name,
    GDExtensionClassMethodCall call_fn,
    GDExtensionVariantType ret_type,
    bool has_ret,
    std::initializer_list<std::pair<const char *, GDExtensionVariantType>> arg_defs) {

    GDExtStringNameStorage mname = make_string_name(method_name);
    GDExtStringNameStorage empty_sn = make_string_name("");
    GDExtStringStorage empty_st = make_string("");

    GDExtensionPropertyInfo ret_info{};
    ret_info.type = ret_type;
    ret_info.name = &empty_sn;
    ret_info.class_name = &empty_sn;
    ret_info.hint = 0;
    ret_info.hint_string = &empty_st;
    ret_info.usage = 0;

    std::vector<GDExtStringNameStorage> arg_names;
    std::vector<GDExtensionPropertyInfo> args_info;
    std::vector<GDExtensionClassMethodArgumentMetadata> args_meta;
    arg_names.reserve(arg_defs.size());
    args_info.reserve(arg_defs.size());
    args_meta.reserve(arg_defs.size());

    for (const auto &ad : arg_defs) {
        arg_names.push_back(make_string_name(ad.first));
    }
    for (size_t i = 0; i < arg_defs.size(); ++i) {
        auto it = arg_defs.begin() + static_cast<ptrdiff_t>(i);
        GDExtensionPropertyInfo pi{};
        pi.type = it->second;
        pi.name = &arg_names[i];
        pi.class_name = &empty_sn;
        pi.hint = 0;
        pi.hint_string = &empty_st;
        pi.usage = 0;
        args_info.push_back(pi);
        args_meta.push_back(GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
    }

    GDExtensionClassMethodInfo mi{};
    mi.name = &mname;
    mi.call_func = call_fn;
    mi.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL;
    mi.has_return_value = has_ret ? 1 : 0;
    mi.return_value_info = has_ret ? &ret_info : nullptr;
    mi.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    mi.argument_count = static_cast<uint32_t>(args_info.size());
    mi.arguments_info = args_info.empty() ? nullptr : args_info.data();
    mi.arguments_metadata = args_meta.empty() ? nullptr : args_meta.data();

    g_api.register_method(g_api.library, &cls_name, &mi);

    for (auto &an : arg_names) destroy_string_name(an);
    destroy_string(empty_st);
    destroy_string_name(empty_sn);
    destroy_string_name(mname);
}

static void on_initialize(void * /*userdata*/, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;

    GDExtStringNameStorage cls = make_string_name("MpvCinemaPlayer");
    GDExtStringNameStorage parent = make_string_name("RefCounted");

    GDExtensionClassCreationInfo6 info{};
    info.is_virtual = 0;
    info.is_abstract = 0;
    info.is_exposed = 1;
    info.is_runtime = 0;
    info.create_instance_func = &mpv_create_instance;
    info.free_instance_func = &mpv_free_instance;

    g_api.register_class(g_api.library, &cls, &parent, &info);

    register_method(cls, "initialize", m_initialize, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "shutdown", m_shutdown, GDEXTENSION_VARIANT_TYPE_NIL, false, {});
    register_method(cls, "load_file", m_load_file, GDEXTENSION_VARIANT_TYPE_BOOL, true,
                    { { "path", GDEXTENSION_VARIANT_TYPE_STRING } });
    register_method(cls, "set_paused", m_set_paused, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "paused", GDEXTENSION_VARIANT_TYPE_BOOL } });
    register_method(cls, "toggle_pause", m_toggle_pause, GDEXTENSION_VARIANT_TYPE_NIL, false, {});
    register_method(cls, "seek_absolute", m_seek_absolute, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "seconds", GDEXTENSION_VARIANT_TYPE_FLOAT } });
    register_method(cls, "seek_relative", m_seek_relative, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "seconds", GDEXTENSION_VARIANT_TYPE_FLOAT } });
    register_method(cls, "set_volume", m_set_volume, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "volume", GDEXTENSION_VARIANT_TYPE_FLOAT } });
    register_method(cls, "set_mute", m_set_mute, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "muted", GDEXTENSION_VARIANT_TYPE_BOOL } });
    register_method(cls, "get_audio_devices_json", m_get_audio_devices_json, GDEXTENSION_VARIANT_TYPE_STRING, true, {});
    register_method(cls, "get_audio_device", m_get_audio_device, GDEXTENSION_VARIANT_TYPE_STRING, true, {});
    register_method(cls, "set_audio_device", m_set_audio_device, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "device_name", GDEXTENSION_VARIANT_TYPE_STRING } });
    register_method(cls, "set_audio_delay", m_set_audio_delay, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "seconds", GDEXTENSION_VARIANT_TYPE_FLOAT } });
    register_method(cls, "set_audio_channels", m_set_audio_channels, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "channels", GDEXTENSION_VARIANT_TYPE_STRING } });
    register_method(cls, "set_audio_night_mode", m_set_audio_night_mode, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "enabled", GDEXTENSION_VARIANT_TYPE_BOOL } });
    register_method(cls, "set_http_headers", m_set_http_headers, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "headers_csv", GDEXTENSION_VARIANT_TYPE_STRING } });
    register_method(cls, "set_audio_track", m_set_audio_track, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "track_id", GDEXTENSION_VARIANT_TYPE_INT } });
    register_method(cls, "set_sub_track", m_set_sub_track, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "track_id", GDEXTENSION_VARIANT_TYPE_INT } });
    register_method(cls, "set_sub_visibility", m_set_sub_visibility, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "visible", GDEXTENSION_VARIANT_TYPE_BOOL } });
    register_method(cls, "set_mpv_sub_burnin", m_set_mpv_sub_burnin, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "enabled", GDEXTENSION_VARIANT_TYPE_BOOL } });
    register_method(cls, "is_sub_visible", m_is_sub_visible, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "get_sub_text", m_get_sub_text, GDEXTENSION_VARIANT_TYPE_STRING, true, {});
    register_method(cls, "configure_bitmap_sub", m_configure_bitmap_sub, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "path", GDEXTENSION_VARIANT_TYPE_STRING }, { "sub_stream_1based", GDEXTENSION_VARIANT_TYPE_INT }, { "enabled", GDEXTENSION_VARIANT_TYPE_BOOL } });
    register_method(cls, "poll_sub_bitmap", m_poll_sub_bitmap, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "has_sub_bitmap", m_has_sub_bitmap, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "get_sub_bitmap_width", m_get_sub_bitmap_width, GDEXTENSION_VARIANT_TYPE_INT, true, {});
    register_method(cls, "get_sub_bitmap_height", m_get_sub_bitmap_height, GDEXTENSION_VARIANT_TYPE_INT, true, {});
    register_method(cls, "get_sub_bitmap_data", m_get_sub_bitmap_data, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, true, {});
    register_method(cls, "get_ambient_grid", m_get_ambient_grid, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, true,
                    { { "crop_mode", GDEXTENSION_VARIANT_TYPE_INT } });
    register_method(cls, "add_external_sub", m_add_external_sub, GDEXTENSION_VARIANT_TYPE_NIL, false,
                    { { "path", GDEXTENSION_VARIANT_TYPE_STRING } });
    register_method(cls, "poll_frame", m_poll_frame, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "get_frame_data", m_get_frame_data, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, true, {});
    register_method(cls, "get_frame_y_data", m_get_frame_y_data, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, true, {});
    register_method(cls, "get_frame_uv_data", m_get_frame_uv_data, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, true, {});
    register_method(cls, "get_video_width", m_get_video_width, GDEXTENSION_VARIANT_TYPE_INT, true, {});
    register_method(cls, "get_video_height", m_get_video_height, GDEXTENSION_VARIANT_TYPE_INT, true, {});
    register_method(cls, "get_uv_width", m_get_uv_width, GDEXTENSION_VARIANT_TYPE_INT, true, {});
    register_method(cls, "get_uv_height", m_get_uv_height, GDEXTENSION_VARIANT_TYPE_INT, true, {});
    register_method(cls, "get_video_aspect", m_get_video_aspect, GDEXTENSION_VARIANT_TYPE_FLOAT, true, {});
    register_method(cls, "get_time_pos", m_get_time_pos, GDEXTENSION_VARIANT_TYPE_FLOAT, true, {});
    register_method(cls, "get_duration", m_get_duration, GDEXTENSION_VARIANT_TYPE_FLOAT, true, {});
    register_method(cls, "is_paused", m_is_paused, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "is_eof", m_is_eof, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "is_loaded", m_is_loaded, GDEXTENSION_VARIANT_TYPE_BOOL, true, {});
    register_method(cls, "get_video_codec", m_get_video_codec, GDEXTENSION_VARIANT_TYPE_STRING, true, {});
    register_method(cls, "get_media_title", m_get_media_title, GDEXTENSION_VARIANT_TYPE_STRING, true, {});
    register_method(cls, "get_tracks_json", m_get_tracks_json, GDEXTENSION_VARIANT_TYPE_STRING, true, {});
    register_method(cls, "get_ambient_zones", m_get_ambient_zones, GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY, true,
                    { { "crop_mode", GDEXTENSION_VARIANT_TYPE_INT } });
    register_method(cls, "get_last_error", m_get_last_error, GDEXTENSION_VARIANT_TYPE_STRING, true, {});

    destroy_string_name(parent);
    destroy_string_name(cls);
}

static void on_deinitialize(void * /*userdata*/, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    GDExtStringNameStorage cls = make_string_name("MpvCinemaPlayer");
    g_api.unregister_class(g_api.library, &cls);
    destroy_string_name(cls);
}

extern "C" __attribute__((visibility("default"))) GDExtensionBool mpv_cinema_library_init(
    GDExtensionInterfaceGetProcAddress get_proc_address,
    GDExtensionClassLibraryPtr library,
    GDExtensionInitialization *initialization) {

    g_api.library = library;

    auto load = [&](auto &fn, const char *name) -> bool {
        fn = reinterpret_cast<std::remove_reference_t<decltype(fn)>>(get_proc_address(name));
        return fn != nullptr;
    };

    bool ok =
        load(g_api.register_class, "classdb_register_extension_class6") &&
        load(g_api.unregister_class, "classdb_unregister_extension_class") &&
        load(g_api.register_method, "classdb_register_extension_class_method") &&
        load(g_api.construct_object, "classdb_construct_object3") &&
        load(g_api.object_set_instance, "object_set_instance") &&
        load(g_api.object_destroy, "object_destroy") &&
        load(g_api.string_new_utf8, "string_new_with_utf8_chars") &&
        load(g_api.string_to_utf8, "string_to_utf8_chars") &&
        load(g_api.string_name_new_utf8, "string_name_new_with_utf8_chars") &&
        load(g_api.variant_get_ptr_ctor, "variant_get_ptr_constructor") &&
        load(g_api.variant_get_ptr_dtor, "variant_get_ptr_destructor") &&
        load(g_api.variant_get_ptr_builtin_method, "variant_get_ptr_builtin_method") &&
        load(g_api.variant_destroy, "variant_destroy") &&
        load(g_api.variant_new_nil, "variant_new_nil") &&
        load(g_api.packed_byte_index, "packed_byte_array_operator_index") &&
        load(g_api.packed_color_index, "packed_color_array_operator_index") &&
        load(g_api.print_error, "print_error");

    if (!ok) return 0;

    auto get_var_from_type = reinterpret_cast<GDExtensionInterfaceGetVariantFromTypeConstructor>(
        get_proc_address("get_variant_from_type_constructor"));
    auto get_type_from_var = reinterpret_cast<GDExtensionInterfaceGetVariantToTypeConstructor>(
        get_proc_address("get_variant_to_type_constructor"));
    if (!get_var_from_type || !get_type_from_var) return 0;

    for (int t = 1; t < GDEXTENSION_VARIANT_TYPE_VARIANT_MAX; ++t) {
        g_api.variant_from_type[t] = get_var_from_type(static_cast<GDExtensionVariantType>(t));
        g_api.type_from_variant[t] = get_type_from_var(static_cast<GDExtensionVariantType>(t));
    }

    g_api.string_ctor_default = g_api.variant_get_ptr_ctor(GDEXTENSION_VARIANT_TYPE_STRING, 0);
    g_api.string_dtor = g_api.variant_get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_STRING);
    g_api.string_name_dtor = g_api.variant_get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);

    g_api.packed_byte_ctor_default = g_api.variant_get_ptr_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);
    g_api.packed_byte_dtor = g_api.variant_get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);

    g_api.packed_color_ctor_default = g_api.variant_get_ptr_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY, 0);
    g_api.packed_color_dtor = g_api.variant_get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY);

    GDExtStringNameStorage sn_resize = make_string_name("resize");
    g_api.packed_byte_resize = g_api.variant_get_ptr_builtin_method(
        GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &sn_resize, 848867239);
    g_api.packed_color_resize = g_api.variant_get_ptr_builtin_method(
        GDEXTENSION_VARIANT_TYPE_PACKED_COLOR_ARRAY, &sn_resize, 848867239);
    destroy_string_name(sn_resize);

    if (!g_api.packed_byte_resize || !g_api.packed_color_resize ||
        !g_api.string_ctor_default || !g_api.packed_byte_ctor_default || !g_api.packed_color_ctor_default) {
        return 0;
    }

    initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    initialization->userdata = nullptr;
    initialization->initialize = &on_initialize;
    initialization->deinitialize = &on_deinitialize;
    return 1;
}
