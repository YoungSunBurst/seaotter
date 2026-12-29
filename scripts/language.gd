class_name Language
## The language of every text in the game. The scripts hold the Korean texts;
## assets/words.csv has what they are called in the others. What has no
## translation is shown in Korean.

const FILE := "user://settings.cfg"
## As each is called by those who speak it.
const NAMES: Dictionary[String, String] = {
	"ko": "한국어", "en": "English", "es": "Español", "ja": "日本語", "zh": "中文",
}
## A browser lends no fonts of the device, so there these small ones (only the
## letters the game uses, and all of Hangul) stand in for Korean, Japanese and
## Chinese. Noto Sans, under the SIL Open Font License (assets/fonts/OFL.txt).
const WEB_FONTS: Dictionary[String, String] = {
	"ko": "res://assets/fonts/NotoSansKR-web.woff2",
	"ja": "res://assets/fonts/NotoSansJP-web.woff2",
	"zh": "res://assets/fonts/NotoSansSC-web.woff2",
}


## Use the language chosen before, or else the device's.
static func load_mine() -> void:
	var file := ConfigFile.new()
	file.load(FILE)
	var chosen: Variant = file.get_value("settings", "language", "")
	if not chosen is String or not NAMES.has(chosen):
		chosen = OS.get_locale_language()
	TranslationServer.set_locale(chosen if NAMES.has(chosen) else "en")
	_fit_fonts()


static func choose(code: String) -> void:
	TranslationServer.set_locale(code)
	_fit_fonts()
	var file := ConfigFile.new()
	file.load(FILE)
	file.set_value("settings", "language", code)
	file.save(FILE)


static func current() -> String:
	return TranslationServer.get_locale().left(2)


## In a browser: the font for the language in use first, as Chinese and
## Japanese draw some of the same letters differently.
static func _fit_fonts() -> void:
	if not OS.has_feature("web"):
		return
	var order: Array[String] = ["ko", "ja", "zh"]
	if current() in order:
		order.erase(current())
		order.push_front(current())
	var fonts: Array[Font] = []
	for code in order:
		fonts.append(load(WEB_FONTS[code]) as Font)
	ThemeDB.fallback_font.fallbacks = fonts
