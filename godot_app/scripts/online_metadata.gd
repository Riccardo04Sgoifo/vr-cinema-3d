class_name OnlineMetadata
extends Node

# Zero-key public movie & TV series database metadata & poster fetcher (async & offline-safe).
# Strict verification: better to attach NO metadata than a wrong/random match!
# Sources:
#   1. IMDb public suggestion JSON (Movies + TV Series + Mini-Series, strict normalized title & year scoring)
#   2. Wikipedia Search + REST Summary (strict title match + media-type guard for synopsis/fallback poster)
# Cached persistently at user://online_movie_cache.json + user://posters/<md5>.png

signal online_metadata_ready(path: String, info: Dictionary)

const CACHE_PATH := "user://online_movie_cache.json"
const CACHE_VERSION := 2
const POSTERS_DIR := "user://posters"
const USER_AGENT := "VRCinema3D/1.0 (https://github.com)"

const STRIP_TOKENS := [
	"bluray", "blu-ray", "blu", "ray", "bdrip", "brrip", "remux", "webrip", "web-dl", "webdl",
	"hdrip", "dvdrip", "hdtv", "pdtv", "dvd", "3d", "sbs", "full-sbs", "fullsbs", "fsbs",
	"half-sbs", "halfsbs", "hsbs", "ou", "full-ou", "fou", "half-ou", "hou", "tab", "mvc", "iso",
	"2160p", "1080p", "720p", "480p", "2160", "1080", "720", "480", "4k", "uhd", "hevc", "h265",
	"x265", "h264", "x264", "av1", "vp9", "xvid", "divx", "10bit", "8bit", "10-bit", "8-bit",
	"hdr", "hdr10", "hdr10plus", "dv", "dolby", "vision", "atmos", "truehd", "dts-hd", "dtshd",
	"dts", "ac3", "eac3", "ddp", "ddp5", "dd5", "aac", "flac", "mp3", "proper", "repack",
	"extended", "imax", "unrated", "directors", "cut", "edition", "remastered", "uncut",
	"multi", "dual", "eng", "ita", "ger", "fre", "spa", "jpn", "sub", "subs", "subita", "multisub",
	"nf", "amzn", "dsnp", "hmax", "atvp", "hulu", "yify", "yts", "rarbg", "sparks", "fgt",
	"ntb", "flux", "galaxyrg", "tgx", "qxr", "tigole", "complete", "collection", "trilogy",
	"sample", "trailer", "bonus", "extras",
]

const STOP_WORDS := ["the", "a", "an", "of", "and", "in", "on", "at", "to", "for", "by"]

const MEDIA_KEYWORDS := [
	"film", "movie", "television", "tv series", "tv show", "miniseries", "mini-series",
	"sitcom", "anime", "documentary", "animated", "cinema", "directed by", "created by",
	"starring", "drama series", "comedy series", "science fiction", "sci-fi", "thriller",
	"action series", "fantasy series", "web series", "streaming series", "screenplay",
]

var enabled := true
var _cache: Dictionary = {}  # query_key -> { title, year, media_type, tagline, cast, plot, poster_file }
var _poster_tex_cache: Dictionary = {}  # poster_file -> ImageTexture
var _queue: Array[Dictionary] = []  # [{ path, key, title, year, is_tv }]
var _queued_keys: Dictionary = {}
var _http: HTTPRequest
var _busy := false
var _cur_job: Dictionary = {}
var _cur_result: Dictionary = {}
var _imdb_verified := false
var _stage := 0  # 1=imdb, 2=wiki_search, 3=wiki_summary, 4=poster
var _dirty := false
var _save_timer := 0.0


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(POSTERS_DIR)
	_load_cache()
	_http = HTTPRequest.new()
	_http.timeout = 6.5
	_http.max_redirects = 4
	add_child(_http)
	_http.request_completed.connect(_on_request_completed)


func _exit_tree() -> void:
	if _dirty:
		_save_cache()


func _process(delta: float) -> void:
	if _dirty:
		_save_timer += delta
		if _save_timer >= 2.5:
			_save_timer = 0.0
			_save_cache()
	if not _busy and enabled and not _queue.is_empty():
		_start_next_job()


func set_enabled(on: bool) -> void:
	enabled = on
	if not on:
		clear_queue()


func clear_queue() -> void:
	_queue.clear()
	_queued_keys.clear()


func invalidate_paths(paths: Array) -> void:
	for p in paths:
		var cleaned := clean_movie_title(String(p))
		var key := _make_query_key(cleaned["title"], cleaned["year"], bool(cleaned["is_tv"]))
		_cache.erase(key)
		_queued_keys.erase(key)
	_dirty = true


static func clean_movie_title(filename: String, force_tv_hint: bool = false) -> Dictionary:
	var raw_file := filename.get_file()
	# Strip extension only if it looks like a video extension (preserve folder names with dots!)
	var ext := raw_file.get_extension().to_lower()
	var base := raw_file.get_basename() if ext in ["mkv", "mp4", "mov", "webm", "avi", "m4v", "ts", "m2ts", "mpg", "mpeg", "flv", "wmv", "ogv"] else raw_file

	# Reject obvious camera/recording/generic clip names immediately
	var re_junk := RegEx.new()
	re_junk.compile("^(?:vid|img|dsc|pxl|mov|rec|clip|video|test|sample|screen|recording)[_\\-\\s0-9]*$")
	if re_junk.search(base.to_lower().strip_edges()) != null:
		return { "title": "", "year": "", "is_tv": false }

	var year := ""
	var re_year := RegEx.new()
	re_year.compile("(?:^|[^0-9])(19[2-9][0-9]|20[0-3][0-9])(?:[^0-9]|$)")
	var ym := re_year.search(base)
	if ym:
		year = ym.get_string(1)

	# Detect & truncate TV season/episode markers (S01E02, S01, Season 1, 1x02, Episode 3, Complete Series)
	var is_tv := force_tv_hint
	var re_tv := RegEx.new()
	re_tv.compile("(?i)(?:^|[\\s._\\-\\[\\(])(s\\d{1,2}(?:e\\d{1,3}|\\s*-\\s*s?\\d{1,2})?|season[\\s._\\-]*\\d{1,2}|stagione[\\s._\\-]*\\d{1,2}|\\d{1,2}x\\d{1,3}|ep(?:isode)?[\\s._\\-]*\\d{1,3}|complete[\\s._\\-]*series|miniseries|mini-series)(?:$|[\\s._\\-\\]\\)])")
	var tvm := re_tv.search(base)
	var cut_base := base
	if tvm:
		is_tv = true
		var cut_pos := tvm.get_start()
		if cut_pos >= 2:
			cut_base = base.substr(0, cut_pos)

	var re_brack := RegEx.new()
	re_brack.compile("\\[[^\\]]*\\]|\\([^\\)]*\\)")
	var s := re_brack.sub(cut_base, " ", true)
	s = s.replace("_", " ").replace(".", " ").replace("-", " ")

	var words: Array[String] = []
	for raw_w in s.split(" ", false):
		var low := raw_w.to_lower().strip_edges()
		if low.is_empty():
			continue
		if low == year:
			break  # Everything after release year in media filenames is usually technical tags
		if low in STRIP_TOKENS:
			# Technical tags almost always trail the title; stop once we already have title words
			if not words.is_empty():
				break
			continue
		if low.length() <= 2 and low.is_valid_int() and not words.is_empty():
			continue
		words.append(raw_w)

	var title := " ".join(words).strip_edges()
	# Must contain at least 2 letters so pure numbers/codes don't trigger bogus searches
	var alpha_count := 0
	for i in range(title.length()):
		var c := title.substr(i, 1).to_lower()
		if c >= "a" and c <= "z":
			alpha_count += 1
	if alpha_count < 2:
		title = ""
	return { "title": title, "year": year, "is_tv": is_tv }


func has_verified_cache_for_file(path: String, force_tv_hint: bool = false) -> bool:
	var info := get_cached_for_file(path, force_tv_hint)
	return not info.is_empty() and bool(info.get("verified", false))


func get_cached_for_file(path: String, force_tv_hint: bool = false) -> Dictionary:
	var cleaned := clean_movie_title(path, force_tv_hint)
	if String(cleaned["title"]).is_empty():
		return {}
	var key := _make_query_key(cleaned["title"], cleaned["year"], bool(cleaned["is_tv"]))
	if _cache.has(key):
		var entry: Dictionary = _cache[key]
		if bool(entry.get("verified", false)):
			return entry
	return {}


func request_lookup(path: String, force_tv_hint: bool = false) -> Dictionary:
	var cleaned := clean_movie_title(path, force_tv_hint)
	var title: String = cleaned["title"]
	var year: String = cleaned["year"]
	var is_tv: bool = bool(cleaned["is_tv"])
	if title.length() < 2:
		return {}
	var key := _make_query_key(title, year, is_tv)
	if _cache.has(key):
		var entry: Dictionary = _cache[key]
		return entry if bool(entry.get("verified", false)) else {}
	if not enabled:
		return {}
	if not _queued_keys.has(key):
		_queued_keys[key] = true
		_queue.append({ "path": path, "key": key, "title": title, "year": year, "is_tv": is_tv })
	return {}


func get_poster_texture(info: Dictionary) -> ImageTexture:
	var pf: String = String(info.get("poster_file", ""))
	if pf.is_empty():
		return null
	if _poster_tex_cache.has(pf):
		return _poster_tex_cache[pf]
	if not FileAccess.file_exists(pf):
		return null
	var img := Image.load_from_file(pf)
	if img == null or img.is_empty():
		return null
	var tex := ImageTexture.create_from_image(img)
	_poster_tex_cache[pf] = tex
	return tex


func _make_query_key(title: String, year: String, is_tv: bool = false) -> String:
	return title.to_lower().strip_edges() + "|" + year + ("|tv" if is_tv else "|mv")


func _start_next_job() -> void:
	_cur_job = _queue.pop_front()
	_imdb_verified = false
	_cur_result = {
		"verified": false,
		"title": String(_cur_job["title"]),
		"year": String(_cur_job["year"]),
		"media_type": "tv" if bool(_cur_job.get("is_tv", false)) else "movie",
		"tagline": "",
		"cast": "",
		"plot": "",
		"poster_url": "",
		"poster_file": "",
	}
	_busy = true
	_stage = 1

	var title: String = _cur_job["title"]
	var first_char := "a"
	for i in range(title.length()):
		var ch := title.substr(i, 1).to_lower()
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			first_char = ch
			break
	var url := "https://v3.sg.media-imdb.com/suggestion/%s/%s.json" % [first_char, title.to_lower().uri_encode()]
	var headers := PackedStringArray(["User-Agent: Mozilla/5.0"])
	var err := _http.request(url, headers)
	if err != OK:
		_start_wiki_search()


func _start_wiki_search() -> void:
	_stage = 2
	var query := String(_cur_result["title"]) if _imdb_verified else String(_cur_job["title"])
	var yr := String(_cur_result["year"]) if _imdb_verified else String(_cur_job["year"])
	if not yr.is_empty():
		query += " " + yr
	var is_tv := (String(_cur_result.get("media_type", "")) == "tv") or bool(_cur_job.get("is_tv", false))
	query += " TV series" if is_tv else " film"
	var url := "https://en.wikipedia.org/w/api.php?action=query&list=search&srsearch=%s&srlimit=3&format=json" % query.uri_encode()
	var headers := PackedStringArray(["User-Agent: " + USER_AGENT])
	var err := _http.request(url, headers)
	if err != OK:
		_start_poster_or_finish()


func _start_wiki_summary(wiki_title: String) -> void:
	_stage = 3
	var slug := wiki_title.replace(" ", "_").uri_encode()
	var url := "https://en.wikipedia.org/api/rest_v1/page/summary/" + slug
	var headers := PackedStringArray(["User-Agent: " + USER_AGENT])
	var err := _http.request(url, headers)
	if err != OK:
		_start_poster_or_finish()


func _start_poster_or_finish() -> void:
	if not bool(_cur_result.get("verified", false)):
		_finish_job()
		return
	var purl := String(_cur_result.get("poster_url", ""))
	if purl.is_empty():
		_finish_job()
		return
	_stage = 4
	var headers := PackedStringArray(["User-Agent: " + USER_AGENT])
	var err := _http.request(purl, headers)
	if err != OK:
		_finish_job()


func _on_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200 and not body.is_empty():
		match _stage:
			1:
				_parse_imdb(body.get_string_from_utf8())
				_start_wiki_search()
				return
			2:
				var wt := _parse_wiki_search(body.get_string_from_utf8())
				if not wt.is_empty():
					_start_wiki_summary(wt)
					return
				_start_poster_or_finish()
				return
			3:
				_parse_wiki_summary(body.get_string_from_utf8())
				_start_poster_or_finish()
				return
			4:
				_save_poster_image(body)
				_finish_job()
				return
	match _stage:
		1: _start_wiki_search()
		2: _start_poster_or_finish()
		3: _start_poster_or_finish()
		_: _finish_job()


func _parse_imdb(text: String) -> void:
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var arr: Variant = parsed.get("d", [])
	if not (arr is Array) or arr.is_empty():
		return

	var query_title: String = String(_cur_job.get("title", ""))
	var target_year: String = String(_cur_job.get("year", ""))
	var is_tv_hint: bool = bool(_cur_job.get("is_tv", false))

	var best: Dictionary = {}
	var best_score := 0.0
	var best_is_tv := false

	for item in arr:
		if not (item is Dictionary):
			continue
		var qid := str(item.get("qid", "")).to_lower()
		var qlabel := str(item.get("q", "")).to_lower()
		var is_movie := (qid in ["movie", "tvmovie", "short", "tvspecial"]) or qlabel.contains("feature") or qlabel.contains("tv movie")
		var is_series := (qid in ["tvseries", "tvminiseries"]) or qlabel.contains("tv series") or qlabel.contains("tv mini")
		if not is_movie and not is_series:
			continue

		var ret_title := String(item.get("l", ""))
		var item_year := str(int(item["y"])) if item.has("y") and int(item["y"]) >= 1900 else ""
		var sc := _score_title_match(query_title, ret_title, target_year, item_year)
		if sc < 0.78:
			continue

		# Type affinity bonus / guard: if filename explicitly had S01E02/Season/TV folder, strongly prefer TV series
		if is_tv_hint:
			if is_series:
				sc += 0.14
			elif sc < 0.98:
				continue
		else:
			if is_movie:
				sc += 0.05

		if sc > best_score:
			best_score = sc
			best = item
			best_is_tv = is_series

	if best.is_empty():
		return

	_imdb_verified = true
	_cur_result["verified"] = true
	_cur_result["title"] = String(best.get("l", ""))
	_cur_result["media_type"] = "tv" if best_is_tv else "movie"
	if best.has("y") and int(best["y"]) >= 1900:
		_cur_result["year"] = str(int(best["y"]))
	if not String(best.get("s", "")).is_empty():
		_cur_result["cast"] = String(best["s"])
	var img_info: Variant = best.get("i", {})
	if img_info is Dictionary:
		var iu := String(img_info.get("imageUrl", ""))
		if iu.contains("m.media-amazon.com") and iu.contains("_V1_"):
			var idx := iu.find("_V1_")
			iu = iu.substr(0, idx) + "_V1_SX300.jpg"
		if not iu.is_empty():
			_cur_result["poster_url"] = iu


static func _normalize_title_words(raw: String) -> Array[String]:
	var s := raw.to_lower().strip_edges()
	s = s.replace("&", " and ")
	var clean := ""
	for i in range(s.length()):
		var ch := s.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			clean += ch
		elif ch == "'" or ch == "’":
			continue  # "don't" -> "dont", "schindler's" -> "schindlers"
		else:
			clean += " "
	var out: Array[String] = []
	for w in clean.split(" ", false):
		if not w.is_empty():
			out.append(w)
	# Strip leading article ("the", "a", "an") if there are other words
	if out.size() > 1 and out[0] in ["the", "a", "an"]:
		out.remove_at(0)
	return out


static func _score_title_match(query: String, candidate: String, target_year: String, item_year: String) -> float:
	# Hard year consistency check when both are known
	if not target_year.is_empty() and not item_year.is_empty():
		if abs(int(target_year) - int(item_year)) > 2:
			return 0.0

	var qw := _normalize_title_words(query)
	var cw := _normalize_title_words(candidate)
	if qw.is_empty() or cw.is_empty():
		return 0.0

	var q_joined := " ".join(qw)
	var c_joined := " ".join(cw)
	var year_bonus := 0.08 if (not target_year.is_empty() and target_year == item_year) else 0.0

	if q_joined == c_joined:
		return 1.0 + year_bonus

	# Single-word titles (e.g. "Dark", "Lost", "Dune", "Alien") MUST match exactly!
	# Never match "Dark" -> "The Dark Knight" or "Lost" -> "Lost in Space".
	if qw.size() == 1:
		return 0.0

	# Word-set exact overlap (whole words only, never substring!)
	var c_set: Dictionary = {}
	for w in cw:
		c_set[w] = true
	var q_set: Dictionary = {}
	for w in qw:
		q_set[w] = true

	var inter := 0
	var sig_q := 0
	var sig_hits := 0
	for w in q_set.keys():
		var is_sig := not (String(w) in STOP_WORDS)
		if is_sig:
			sig_q += 1
		if c_set.has(w):
			inter += 1
			if is_sig:
				sig_hits += 1

	var union_sz := q_set.size() + c_set.size() - inter
	var jaccard := float(inter) / float(maxi(1, union_sz))

	# Every significant word of a 2-word query must match; for 3+ words allow at most 1 mismatch
	if sig_q <= 2 and sig_hits < sig_q:
		return 0.0
	if sig_q >= 3 and float(sig_hits) / float(sig_q) < 0.80:
		return 0.0

	# Candidate cannot have lots of unrelated extra words (prevents "Star Wars" -> "Star Wars Holiday Special Lego")
	if jaccard < 0.72:
		return 0.0

	return jaccard + year_bonus


static func _strip_wiki_disambig(wiki_title: String) -> Dictionary:
	var idx := wiki_title.find("(")
	if idx > 0 and wiki_title.ends_with(")"):
		return {
			"base": wiki_title.substr(0, idx).strip_edges(),
			"disambig": wiki_title.substr(idx + 1, wiki_title.length() - idx - 2).to_lower(),
		}
	return { "base": wiki_title.strip_edges(), "disambig": "" }


func _parse_wiki_search(text: String) -> String:
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return ""
	var hits: Variant = parsed.get("query", {}).get("search", [])
	if not (hits is Array) or hits.is_empty():
		return ""
	var expected := String(_cur_result["title"]) if _imdb_verified else String(_cur_job.get("title", ""))
	var yr := String(_cur_result["year"]) if _imdb_verified else String(_cur_job.get("year", ""))
	var best_title := ""
	var best_sc := 0.0
	for h in hits:
		if not (h is Dictionary):
			continue
		var wt := String(h.get("title", ""))
		var parts := _strip_wiki_disambig(wt)
		var sc := _score_title_match(expected, String(parts["base"]), yr, "")
		if sc >= 0.80:
			var dis := String(parts["disambig"])
			if dis.contains("film") or dis.contains("series") or dis.contains("tv") or dis.contains("anime"):
				sc += 0.12
			if sc > best_sc:
				best_sc = sc
				best_title = wt
	return best_title


func _parse_wiki_summary(text: String) -> void:
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var wt := String(parsed.get("title", ""))
	if wt.is_empty():
		return
	var parts := _strip_wiki_disambig(wt)
	var expected := String(_cur_result["title"]) if _imdb_verified else String(_cur_job.get("title", ""))
	var yr := String(_cur_result["year"]) if _imdb_verified else String(_cur_job.get("year", ""))
	if _score_title_match(expected, String(parts["base"]), yr, "") < 0.80:
		return

	var desc := String(parsed.get("description", ""))
	var ext := String(parsed.get("extract", ""))
	var combined_low := (String(parts["disambig"]) + " " + desc + " " + ext.substr(0, 260)).to_lower()
	var is_media := false
	for kw in MEDIA_KEYWORDS:
		if combined_low.contains(kw):
			is_media = true
			break
	if not is_media:
		return

	if not _imdb_verified:
		_cur_result["verified"] = true
		_cur_result["title"] = String(parts["base"])
		if combined_low.contains("series") or combined_low.contains("television") or combined_low.contains("sitcom") or combined_low.contains("miniseries"):
			_cur_result["media_type"] = "tv"

	if not desc.is_empty():
		_cur_result["tagline"] = desc
	if not ext.is_empty():
		_cur_result["plot"] = ext.substr(0, 260)
	if String(_cur_result.get("poster_url", "")).is_empty():
		var thumb: Variant = parsed.get("thumbnail", {})
		if thumb is Dictionary and not String(thumb.get("source", "")).is_empty():
			_cur_result["poster_url"] = String(thumb["source"])


func _save_poster_image(body: PackedByteArray) -> void:
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if body.size() >= 3 and body[0] == 0xFF and body[1] == 0xD8 and body[2] == 0xFF:
		err = img.load_jpg_from_buffer(body)
	elif body.size() >= 4 and body[0] == 0x89 and body[1] == 0x50 and body[2] == 0x4E and body[3] == 0x47:
		err = img.load_png_from_buffer(body)
	elif body.size() >= 12 and body[8] == 0x57 and body[9] == 0x45 and body[10] == 0x42 and body[11] == 0x50:
		err = img.load_webp_from_buffer(body)
	if err != OK or img.is_empty():
		return
	var w := img.get_width()
	var h := img.get_height()
	var max_w := 180
	var max_h := 270
	var scale := minf(float(max_w) / float(maxi(1, w)), float(max_h) / float(maxi(1, h)))
	if scale < 1.0:
		img.resize(maxi(1, int(w * scale)), maxi(1, int(h * scale)), Image.INTERPOLATE_LANCZOS)
	var out_path := POSTERS_DIR.path_join(String(_cur_job["key"]).md5_text() + ".png")
	if img.save_png(out_path) == OK:
		_cur_result["poster_file"] = out_path
		_poster_tex_cache[out_path] = ImageTexture.create_from_image(img)


func _finish_job() -> void:
	var key: String = String(_cur_job.get("key", ""))
	var path: String = String(_cur_job.get("path", ""))
	_queued_keys.erase(key)
	_cur_result.erase("poster_url")
	if bool(_cur_result.get("verified", false)):
		_cache[key] = _cur_result.duplicate(true)
		_dirty = true
		online_metadata_ready.emit(path, _cache[key])
	else:
		# Negative-cache unverified filenames so we don't hammer APIs repeatedly (re-tried on '↻ Meta')
		_cache[key] = { "verified": false }
		_dirty = true
	_busy = false


func _load_cache() -> void:
	if not FileAccess.file_exists(CACHE_PATH):
		return
	var fa := FileAccess.open(CACHE_PATH, FileAccess.READ)
	if not fa:
		return
	var parsed = JSON.parse_string(fa.get_as_text())
	if parsed is Dictionary and int(parsed.get("_version", 0)) == CACHE_VERSION:
		var entries: Variant = parsed.get("entries", {})
		if entries is Dictionary:
			_cache = entries


func _save_cache() -> void:
	_dirty = false
	var fa := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if fa:
		fa.store_string(JSON.stringify({ "_version": CACHE_VERSION, "entries": _cache }))
