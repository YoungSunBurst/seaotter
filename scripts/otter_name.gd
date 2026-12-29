class_name OtterName
## What other players call this otter, such as "배고픈 해달 421": a word and a
## number that the server gives out the first time it sees this otter. There
## are no accounts; the device keeps a random key, and starting all over in the
## settings throws it away, so the otter gets a new name.
##
## The server knows only the number of the word. Each player sees it in their
## own language (assets/words.csv), so 421 is "Hungry Otter 421" in English.

const KEY_FILE := "user://otter_key.cfg"
const KEY_SIZE := 16
## In the order the server counts them (WORDS in its src/friends.rs). Only ever
## add at the end, and raise the count there too.
const WORDS: Array[String] = [
	"배고픈", "귀여운", "깜찍한", "졸린", "동글동글한", "수줍은", "용감한", "느긋한",
	"부지런한", "다정한", "반짝이는", "포근한", "씩씩한", "장난스러운", "호기심 많은", "행복한",
	"신난", "조용한", "똑똑한", "수다스러운", "복슬복슬한", "말랑말랑한", "날쌘", "꿈꾸는",
	"노래하는", "춤추는", "물장구치는", "해맑은", "상냥한", "엉뚱한", "든든한", "차분한",
	"통통한", "작은", "커다란", "먹성 좋은", "명랑한", "따뜻한", "깔끔한", "부드러운",
	"꼼꼼한", "의젓한", "웃는", "멋진", "튼튼한", "사랑스러운", "자유로운", "신비로운",
]


## The name in the player's language; "" for one not known yet.
static func say(name: Vector2i) -> String:
	if name.x <= 0:
		return ""
	var word: String = WORDS[name.y] if name.y >= 0 and name.y < WORDS.size() else ""
	return tr_name(word, name.x)


static func tr_name(word: String, number: int) -> String:
	var pattern := TranslationServer.translate("{word} 해달 {number}")
	var said := pattern.format({"word": TranslationServer.translate(word), "number": number})
	return said.strip_edges()


## This otter's key, made the first time it is needed.
static func my_key() -> PackedByteArray:
	var file := ConfigFile.new()
	if file.load(KEY_FILE) == OK:
		var kept: Variant = file.get_value("otter", "key", "")
		if kept is String and (kept as String).length() == KEY_SIZE * 2:
			var key := (kept as String).hex_decode()
			if key.size() == KEY_SIZE:
				return key
	return new_key()


## From now on another otter, with another name.
static func new_key() -> PackedByteArray:
	var key := Crypto.new().generate_random_bytes(KEY_SIZE)
	var file := ConfigFile.new()
	file.set_value("otter", "key", key.hex_encode())
	file.save(KEY_FILE)
	return key
