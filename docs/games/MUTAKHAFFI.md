# لعبة «متخفّي» (٧.٢ب، v0.0.17): المواصفات والعقد بين القطع

لعبة جماعية جوّا محادثة المجموعة، من ٣ لـ ١٦ لاعب. الكل بيوصله كلمة سرية إلا المتخفّين.
الاسم والتصميم والكلمات من عنّا. نصوص التطبيق **فصحى بسيطة**، التعليقات بالكود شامي.

## القواعد
1. **الدعوة:** عضو بيفتح لعبة وبيختار: الفئات (وحدة أو أكتر)، عدد اللفات (١ لـ ٣، الافتراضي ٢)، و«تلميح للمتخفّي» (الافتراضي شغّال). هو «صاحب الجولة». الباقي بيضغطوا «أنضم».
2. **البداية:** ٣ لاعبين وفوق. المتخفّون: من ١ لـ `min(4, عدد اللاعبين / 3)` (٣=١، ٦=٢، ٩=٣، ١٢=٤).
3. **الدور السري:** كل لاعب بيشوف دوره على موبايله بالضغط المطوّل بس. البريء: الكلمة والفئة. المتخفّي: الفئة بس، ومعها تلميح (اسم المجموعة الفرعية) إذا الخيار شغّال. المتخفّون ما بيعرفوا بعضهن، بيعرفوا العدد بس.
4. **الأسئلة:** التطبيق بيقول «أحمد، اسأل خالد». بكل لفّة كل لاعب بيسأل مرة وبينسأل مرة (عدل)، ما حدا بيسأل حاله، وما بتتكرر نفس الزوجية بين اللفات إذا ممكن، والترتيب عشوائي.
   كل سؤال: يا بينكتب ويا بينحكى بالصوت (زر «سُئل بالصوت»).
   **فرصة المتخفّي بالبداية:** التلميح + إذا طلع المتخفّي بأول سؤال منعيد الخلط مرة وحدة باحتمال النص. (مش ممنوع ١٠٠٪ لأنو وقتها الكل بيعرف إنو أول اتنين أبرياء.)
5. **التصويت:** كل لاعب بيختار `k` أسماء (قد عدد المتخفّين) غير حاله. الأصوات ما بتبيّن قبل النهاية، بيبيّن مين صوّت بس. المتّهمون = أعلى `k`، والمتعادلين على آخر مكان ما بينتّهموا (التعادل نجاة).
6. **الفرصة الأخيرة:** كل متخفّي انكشف بيختار الكلمة من ١٠ خيارات متقاربة. إذا التلميح شغّال: العشرة كلهن من مجموعة الكلمة نفسها (المتخفّي بيعرفها أصلاً)، وإلا خليط من الفئة.
7. **النقاط:** متخفّي نجا من التصويت: ٣. انكشف وعرف الكلمة: ٢. انكشف وغلط: ٠. البريء: ١ عن كل متخفّي صوّت عليه صح، و١ زيادة لكل الأبرياء إذا كل المتخفّين انكشفوا وغلطوا. **فاز الأبرياء** بس إذا كل المتخفّين انكشفوا وغلطوا، وإلا **فاز المتخفّون**.
8. **الوقوف:** لاعب بيطلع: أدواره بتنتخطّى وما مننطر صوته. إذا ضلوا أقل من ٣، أو طلع صاحب الجولة، أو طلع آخر متخفّي (صاحب الجولة بينهيها): بتنتهي بلا نقاط. صاحب الجولة بيقدر يتخطّى دور، يفتح التصويت بكير، يسكّره، يسكّر التخمين، يشيل لاعب، وينهي. وأي لاعب بيقدر ينهيها إذا مرق ٣ دقايق بلا حركة.

## الرسائل (كلها مشفّرة، السيرفر ما بيعرف إنها لعبة، وما في أي تغيير عالسيرفر)
**أحداث المجموعة** (Sender Key، وترتيبها هو `seq` السيرفر، فالكل عنده نفس الترتيب):
`{k:"g", g:"mt", id:<رقم اللعبة>, e:<النوع>, ts, n, p, ...}`

| e | مين | الحقول |
|---|---|---|
| `new` | أي عضو (outer id = id) | `cats:[key]`, `laps`, `hint`, `sc:{accountId:pts}` (نقاط اللعبة السابقة) |
| `j` / `l` | عضو | انضمام / خروج |
| `s` | الصاحب | `pl:[accountId]`, `kn` (عدد المتخفّين؛ `k` محجوز لنوع الرسالة), `cat`, `ask:[[سائل,مسؤول]]` (أرقام بـ pl), `hi`, `hw` |
| `q` | السائل | `i`, `x` (نص السؤال، ٣٠٠ حرف) |
| `a` | المسؤول | `i`, `x` (ينهي الدور) |
| `d` | السائل أو المسؤول (صوتي) أو الصاحب (تخطّي) | `i` |
| `vo` / `vc` | الصاحب | فتح التصويت بكير / تسكيره (نص اللاعبين صوّتوا عالأقل) |
| `v` | لاعب | `to:[أرقام]` (مرة وحدة) |
| `o` | الصاحب (آلي) | `im:[أرقام المتخفّين]`, `s1`, `op:[١٠ كلمات]` إذا حدا انكشف |
| `g` | متخفّي مكشوف | `w` (رقم الخيار، مرة وحدة) |
| `gc` | الصاحب | تسكير التخمين (يلي ما خمّن = غلط) |
| `f` | الصاحب (آلي) | `w` الكلمة, `s2` |
| `x` | الصاحب | `p` لاعب انشال |
| `z` | الصاحب، أو لاعب بعد ٣ دقايق سكون | إنهاء |

`hi = hex(SHA-256("i|"+s1+"|"+id+"|"+أرقام المتخفّين مرتبة بفواصل))`، `hw = hex(SHA-256("w|"+s2+"|"+id+"|"+الكلمة))`، و`s1,s2` = ٣٢ حرف hex عشوائي (SecureRandom). هيك صاحب الجولة ما بيقدر يغيّر المتخفّي أو الكلمة بعد ما بلّشت. `o`/`f` بلا تطابق = بينرفض. بـ `f` الكلمة لازم تكون من `op` إذا في.

**رسائل ثنائية** (من الصاحب لكل لاعب): `{k:"gr", g:<gid>, id, c:<hw تبع البداية>, r:"i"|"c", w?, h?}`. الدور بينستعمل بس إذا من الصاحب و`c` = `hw` البداية المقبولة (إذا البداية انرفضت لأنو لاعب طلع قبلها، الصاحب بيعيدها لحاله بكلمة وأدوار جديدة). المتخفّي ما بتوصله الكلمة أبداً. إعادة الطلب: `{k:"grr", g:<gid>, id}`.

**ممنوع:** سر الجولة (الكلمة، المتخفّين، s1، s2) يطلع من Kotlin لـ Flutter عند الصاحب، أو ينكتب بلوغ، أو بإشعار. الدور ما بيبيّن بالإشعار.

**الكلفة:** المجموعة أكتر من ٥٠ عضو: ما منفتح لعبة (كل حدث بينتوزع عالكل). `push` بس لـ `new` و`s` و`o`.

## الملفات (كل وكيل بملفاته بس)
| الوكيل | الملفات |
|---|---|
| القوانين | `MtRules.kt`, `MtRulesTest.kt` |
| الكلمات | `android/app/src/main/assets/mutakhaffi.json`, `tool/check_words.py` |
| الربط | `Mutakhaffi.kt` وباقي Kotlin |
| الواجهة | كل Dart |

### الكلمات
`{"v":1,"cats":[{"key","label","groups":[{"hint","words":[...]}]}]}`، بهالترتيب:
`object` جماد، `country` بلاد، `plant` نبات، `job` وظيفة، `history` شخصيات تاريخية، `famous` شخصيات مشهورة، `food` طعام، `animal` حيوان.

### `MtRules.kt` (Kotlin صافي: بلا Android ولا org.json)
```kotlin
object MtRules {
  const val NAME = "mt"; const val MIN = 3; const val MAX = 16; const val MAX_IMPS = 4; const val IDLE_MS = 180_000L; const val MAX_TEXT = 300
  enum class Phase { LOBBY, ASK, VOTE, COUNT, GUESS, REVEAL, DONE, CLOSED }
  /** حدث بعد فك التشفير. الحقول يلي مش موجودة = القيمة الافتراضية. */
  data class Ev(val from: String, val type: String, val ts: Long, val i: Int = -1, val x: String = "", val list: List<String> = emptyList(),
    val nums: List<Int> = emptyList(), val pairs: List<Pair<Int,Int>> = emptyList(), val k: Int = 0, val laps: Int = 0, val hint: Boolean = false,
    val cat: String = "", val hi: String = "", val hw: String = "", val salt: String = "", val word: String = "", val scores: Map<String,Int> = emptyMap())
  // list: cats بـ new، pl بـ s، op بـ o | nums: to بـ v، im بـ o | i: الدور، أو w بـ g | x: النص، أو p بـ x | salt: s1 أو s2
  data class Turn(val from: Int, val to: Int, val q: String?, val a: String?, val state: Int) // 0 ناطر، 1 خلص، 2 انتخطّى
  data class State(val id, host, phase, cats, laps, hint, scores: Map<String,Int>, players: List<String> (باللوبي: المنضمّين), left: Set<Int>,
    k, cat, turns: List<Turn>, turn: Int (-1 = خلصوا), votes: Map<Int,List<Int>>, imps: List<Int>, accused: List<Int>, caught: List<Int>,
    options: List<String>, guesses: Map<Int,Int>, word: String?, gains: List<Int>, civWin: Boolean?, last: Long, hi, hw)
  fun reduce(id: String, events: List<Ev>): State?       // ما في new بالأول = null؛ الحدث الغلط بينتجاهل
  fun can(s: State, e: Ev): Boolean                       // نفس الفحص قبل ما نبعت
  fun maxImps(n: Int): Int
  fun order(n: Int, laps: Int, imps: Set<Int>, r: java.util.Random): List<Pair<Int,Int>>
  fun pickImps(n: Int, k: Int, r): List<Int>
  fun options(word: String, group: List<String>, category: List<String>, r): List<String>  // ١٠، منها ٦ عالأكتر من نفس المجموعة مع الكلمة؛ ومع التلميح منناديها options(word, listOf(word), كلمات المجموعة) فبيطلعوا كلهن منها
  fun commitImps(id, s1, imps): String;  fun commitWord(id, s2, word): String
}
```
`COUNT` = ناطرين `o` من الصاحب. `REVEAL` = ناطرين `f`. الصاحب بيبعتهن آلياً.

### العرض (JSON بـ `messages.body` للرسالة، `fx = 3`، وبيوصل لـ Dart بحقل `mt`)
```json
{"g":"mt","ph":"lobby|ask|vote|count|guess|reveal|done|closed","host":"<id>","me":-1,
 "cats":["food"],"cat":"food|null","laps":2,"hint":true,"k":1,"max":1,
 "pl":[{"id":"","name":"","pts":0,"left":false,"me":false}],
 "role":"i|c|null","word":"كلمتي (بريء) أو كلمة النهاية (done)","tip":"تلميح|null",
 "turns":[{"f":0,"t":1,"q":null,"a":null,"s":0}],"turn":0,
 "voted":[0],"myVote":[1],"votes":[[0,[1]]],
 "imps":[1],"accused":[1],"caught":[1],"op":["..."],"guessed":[1],"myGuess":-1,"guess":[[1,4]],
 "gain":[0],"win":"c|i|null","last":0,"idle":180000}
```
`me` = رقمي بـ `pl` أو -1. `votes`/`imps`/`accused`/`caught` فاضيين قبل `o`، و`guess`/`win`/`gain` قبل `done`. بـ `pl` النقاط **قبل** الجولة، و`gain` نقاط الجولة. `role` بيكون null لحد ما يوصل الدور.

### قناة Flutter
- `mtNew {peer, cats, laps, hint}` ← رقم اللعبة (أو خطأ `big_group`).
- `mtAct {peer, id, act, i, text, nums, p, k}` ← bool. `act`: `join leave begin(k) ask(i,text) answer(i,text) done(i) openVote vote(nums) closeVote guess(i) closeGuess kick(p) end role`.
- حدث وصل: `{"kind":"turn","peer","ids":[id],"text":<نص إشعار أو null>}` متل إكس أو؛ `new` بيرجع `{"kind":"text",...}`.
