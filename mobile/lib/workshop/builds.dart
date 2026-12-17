// The guided builds: five from docs/workshop-plan.md §4, then real smelter jobs. Each step is checked from the assembly itself (a join
// exists, a part is on the stage, a refusal was seen), so Next only lights up once he has really done it.
// Finished builds are remembered on the phone.
import 'package:shared_preferences/shared_preferences.dart';

import 'assembly.dart';

/// What a step can look at: the assembly, and the refusal reasons he has run into in this build.
class Progress {
  Progress(this.a, this.refusals);
  final Assembly a;
  final Set<String> refusals;

  int count(String partId) => a.parts.values.where((p) => p.partId == partId).length;

  /// Number of joins between [partA].[portA] and [partB].[portB] (either way round; '*' = any port).
  int joins(String partA, String portA, String partB, String portB) => a.joins.where((j) {
        bool m(End e, String part, String port) => a.parts[e.uid]?.partId == part && (port == '*' || e.port == port);
        return (m(j.a, partA, portA) && m(j.b, partB, portB)) || (m(j.b, partA, portA) && m(j.a, partB, portB));
      }).length;

  bool has(String a1, String p1, String a2, String p2, [int n = 1]) => joins(a1, p1, a2, p2) >= n;
}

class Step {
  const Step(this.en, this.ar, this.done);
  final String en, ar;
  final bool Function(Progress) done;
}

class Check {
  const Check(this.en, this.ar, this.choicesEn, this.choicesAr, this.answer, this.whyEn, this.whyAr);
  final String en, ar;
  final List<String> choicesEn, choicesAr;
  final int answer;
  final String whyEn, whyAr; // shown after the right answer
}

class Build {
  const Build({required this.n, required this.en, required this.ar, required this.teachesEn, required this.teachesAr, required this.parts, required this.steps, required this.check, required this.resultEn, required this.resultAr});
  final int n;
  final String en, ar, teachesEn, teachesAr, resultEn, resultAr;
  final List<(String, String?)> parts; // part id, size (null = default) — what the shelf offers
  final List<Step> steps;
  final Check check;
}

final builds = <Build>[
  Build(
    n: 1,
    en: 'Fit an inspection door on a duct',
    ar: 'ركّب باب تفتيش على دكت',
    teachesEn: 'One snap, and why a door never goes on an open end.',
    teachesAr: 'تركيبة وحدة، وليش الباب ما يركب على فتحة الدكت.',
    parts: const [('duct-straight', null), ('inspection-door', null)],
    steps: [
      Step('Drag the straight duct onto the paper.', 'اسحب الدكت المستقيم على الورقة.', (p) => p.count('duct-straight') >= 1),
      Step('Add the inspection door from the shelf.', 'أضف باب التفتيش من الرف.', (p) => p.count('inspection-door') >= 1),
      Step('Try the door on an open end of the duct. Watch the red rings say why not.', 'جرّب الباب على فتحة الدكت. الحلقات الحمراء بتقول ليش لا.', (p) => p.refusals.contains(reasonB)),
      Step('Now snap it into the cut-out on the side. Look for the green rings.', 'الحين ركّبه في الفتحة اللي على الجنب. دوّر على الحلقات الخضراء.', (p) => p.has('inspection-door', 'frame', 'duct-straight', 'side')),
    ],
    check: const Check(
      'Why does the door go in the side of the duct?',
      'ليش الباب يركب على جنب الدكت؟',
      ['So the duct can be cleaned and checked without taking it apart', 'Because the open ends are too small', 'To let air out'],
      ['عشان ينظف الدكت ويتفحص بدون ما يتفكك', 'لأن الفتحات صغيرة', 'عشان يطلع الهوا'],
      0,
      'The open ends join to more duct. The door is how you reach inside.',
      'الفتحات توصل بدكت ثاني. الباب هو طريقك لداخل الدكت.',
    ),
    resultEn: 'A 120 cm duct with a 50 × 50 cm door set into its side.',
    resultAr: 'دكت ١٢٠ سم وعلى جنبه باب ٥٠ × ٥٠ سم.',
  ),
  Build(
    n: 2,
    en: 'Join two pipes with a flange and a gate valve',
    ar: 'اربط أنبوبين بفلنجة ومحبس بوابي',
    teachesEn: 'Welded joints against bolted joints, and matching sizes.',
    teachesAr: 'اللحام مقابل الربط بالبراغي، وتطابق المقاسات.',
    parts: const [('pipe-straight', null), ('flange-pair', null), ('gate-valve', null)],
    steps: [
      Step('Place a pipe.', 'حط أنبوب.', (p) => p.count('pipe-straight') >= 1),
      Step('Weld a flange set onto its end (the neck goes on the pipe).', 'الحم طقم فلنجة على طرفه (الرقبة على الأنبوب).', (p) => p.has('pipe-straight', '*', 'flange-pair', 'neck')),
      Step('Bolt the gate valve to the flange face.', 'اربط المحبس بوجه الفلنجة بالبراغي.', (p) => p.has('flange-pair', 'face', 'gate-valve', '*')),
      Step('Bolt a second flange set to the other side of the valve.', 'اربط طقم فلنجة ثاني على الجهة الثانية من المحبس.', (p) => p.has('flange-pair', 'face', 'gate-valve', '*', 2)),
      Step('Weld a second pipe onto that flange.', 'الحم أنبوب ثاني على الفلنجة.', (p) => p.has('pipe-straight', '*', 'flange-pair', 'neck', 2)),
    ],
    check: const Check(
      'Why is the valve bolted between two flanges instead of welded in?',
      'ليش المحبس مربوط بين فلنجتين بدل ما يكون ملحوم؟',
      ['So it can be unbolted and replaced without cutting the pipe', 'Because bolts are stronger than welds', "Because valves can't be welded"],
      ['عشان ينفك ويتبدل بدون قص الأنبوب', 'لأن البراغي أقوى من اللحام', 'لأن المحابس ما تنلحم'],
      0,
      'A bolted valve comes out for service; the welded pipe stays.',
      'المحبس المربوط يطلع للصيانة، والأنبوب الملحوم يبقى.',
    ),
    resultEn: 'A straight DN100 line, 441 cm long, with a gate valve in the middle.',
    resultAr: 'خط DN100 مستقيم طوله ٤٤١ سم وفي نصه محبس.',
  ),
  Build(
    n: 3,
    en: 'Safe access platform',
    ar: 'منصة وصول آمنة',
    teachesEn: 'Standing parts on a deck, post–rail–post, and one open edge for access.',
    teachesAr: 'تثبيت القطع على الأرضية، عمود–درابزين–عمود، وحافة وحدة مفتوحة للدخول.',
    parts: const [('grating-panel', null), ('handrail-post', null), ('handrail-section', null), ('ladder', null)],
    steps: [
      Step('Lay two grating panels side by side.', 'حط لوحين جريتنج جنب بعض.', (p) => p.has('grating-panel', '*', 'grating-panel', '*')),
      Step('Stand a post on the back edge of each panel.', 'وقّف عمود على الحافة الخلفية لكل لوح.', (p) => p.joins('handrail-post', 'base', 'grating-panel', '*') >= 2),
      Step('Clamp the handrail between the two posts.', 'ثبّت الدرابزين بين العمودين.', (p) => p.joins('handrail-section', '*', 'handrail-post', '*') >= 2),
      Step('Hook the ladder onto the front edge.', 'علّق السلّم على الحافة الأمامية.', (p) => p.has('ladder', 'top', 'grating-panel', '*')),
    ],
    check: const Check(
      'How high is the top rail of a handrail?',
      'كم ارتفاع الدرابزين العلوي؟',
      ['90 cm', '110 cm', '150 cm'],
      ['٩٠ سم', '١١٠ سم', '١٥٠ سم'],
      1,
      '110 cm (EN ISO 14122-3).',
      '١١٠ سم (EN ISO 14122-3).',
    ),
    resultEn: 'A 200 × 100 cm platform with a rail along the back and a ladder at the front.',
    resultAr: 'منصة ٢٠٠ × ١٠٠ سم بدرابزين من ورا وسلّم من قدام.',
  ),
  Build(
    n: 4,
    en: 'Hang a chain hoist over a pot',
    ar: 'علّق رافعة سلسلة فوق الخلية',
    teachesEn: 'The lifting chain: beam, trolley, hoist, load.',
    teachesAr: 'سلسلة الرفع: الجسر، العربة، الرافعة، الحمل.',
    parts: const [('beam-trolley', null), ('chain-hoist', null), ('steel-tank', null)],
    steps: [
      Step('Place the runway beam with its trolley.', 'حط الجسر مع العربة.', (p) => p.count('beam-trolley') >= 1),
      Step('Hang the hoist from the trolley by its top hook.', 'علّق الرافعة في العربة من خطافها العلوي.', (p) => p.has('chain-hoist', 'top', 'beam-trolley', 'eye')),
      Step('Try hanging the tank straight from the trolley. See why it is refused.', 'جرّب تعلّق الخزان مباشرة في العربة. شوف ليش ينرفض.', (p) => p.refusals.contains(reasonK)),
      Step("Hook the hoist's load hook onto a lifting lug of the tank.", 'علّق خطاف الحمل في عروة رفع الخزان.', (p) => p.has('chain-hoist', 'load', 'steel-tank', '*')),
    ],
    check: const Check(
      'What does "1 t" on the hoist mean?',
      'شنو معنى "١ طن" على الرافعة؟',
      ['It weighs one tonne', 'It may lift at most one tonne (its safe working load)', 'It lifts one tonne per minute'],
      ['وزنها طن', 'أقصى حمل تقدر ترفعه طن (حمل التشغيل الآمن)', 'ترفع طن كل دقيقة'],
      1,
      'Never lift more than the safe working load.',
      'لا ترفع أكثر من حمل التشغيل الآمن أبداً.',
    ),
    resultEn: 'A hoist hanging from a trolley on the beam, hooked onto the tank.',
    resultAr: 'رافعة معلقة في عربة على الجسر ومربوطة بالخزان.',
  ),
  Build(
    n: 5,
    en: 'Guarded access around the anode-change area',
    ar: 'وصول محمي حول منطقة تبديل الأنودات',
    teachesEn: 'Two systems side by side: people stay behind the rail while the load moves.',
    teachesAr: 'نظامين جنب بعض: الناس ورا الدرابزين والحمل يتحرك.',
    parts: const [('grating-panel', null), ('handrail-post', null), ('handrail-section', null), ('ladder', null), ('beam-trolley', null), ('chain-hoist', null), ('steel-tank', null)],
    steps: [
      Step('Build a platform of three grating panels in a row.', 'سوّ منصة من ثلاث ألواح جريتنج ورا بعض.', (p) => p.joins('grating-panel', '*', 'grating-panel', '*') >= 2),
      Step('Rail the side facing the lifting zone: three posts, two rails.', 'حط درابزين على الجهة اللي تطالع منطقة الرفع: ثلاث أعمدة ودرابزينين.', (p) => p.joins('handrail-section', '*', 'handrail-post', '*') >= 4),
      Step('Hook the ladder onto the open edge.', 'علّق السلّم على الحافة المفتوحة.', (p) => p.has('ladder', 'top', 'grating-panel', '*')),
      Step('Splice two runway beams end to end.', 'اربط جسرين ورا بعض.', (p) => p.has('beam-trolley', 'a', 'beam-trolley', 'b') || p.has('beam-trolley', 'b', 'beam-trolley', 'a')),
      Step('Hang the hoist and hook it to the tank.', 'علّق الرافعة واربطها بالخزان.', (p) => p.has('chain-hoist', 'top', 'beam-trolley', 'eye') && p.has('chain-hoist', 'load', 'steel-tank', '*')),
    ],
    check: const Check(
      'Where should people stand while the hoist lifts?',
      'وين يوقف الناس والرافعة ترفع؟',
      ['Under the load, to guide it', 'On the platform, behind the handrail', 'On the ladder'],
      ['تحت الحمل عشان يوجهونه', 'على المنصة ورا الدرابزين', 'على السلّم'],
      1,
      'Never under a suspended load.',
      'أبداً لا توقف تحت حمل معلّق.',
    ),
    resultEn: 'A railed 3 m platform beside a 3 m runway, with the hoist over the tank.',
    resultAr: 'منصة ٣ م بدرابزين جنب جسر ٣ م والرافعة فوق الخزان.',
  ),
  Build(
    n: 6,
    en: 'Supported pipe run that steps down a size',
    ar: 'خط أنابيب على ستاندات وينزل مقاس',
    teachesEn: 'Every pipe rests on a support, sizes change only through a reducer, and a gauge shows the pressure.',
    teachesAr: 'كل أنبوب يرتكز على ستاند، المقاس يتغير بس عن طريق رديوسر، والساعة تبين الضغط.',
    parts: const [('pipe-support', null), ('gauge-spool', null), ('pipe-reducer', 'DN100>DN50'), ('pipe-support', 'DN50')],
    steps: [
      Step('Place a pipe on a support stand (DN100).', 'حط أنبوب على ستاند (DN100).', (p) => p.count('pipe-support') >= 1),
      Step('Join the pressure gauge spool to its end.', 'اربط أنبوب ساعة الضغط على طرفه.', (p) => p.has('pipe-support', '*', 'gauge-spool', '*')),
      Step('Try a DN50 support straight onto the gauge. Read why it refuses.', 'جرّب ستاند DN50 على الساعة مباشرة. اقرا ليش يرفض.', (p) => p.refusals.any((r) => r.contains('different sizes'))),
      Step('Put the reducer on the gauge spool (the big end).', 'ركّب الرديوسر على أنبوب الساعة (الطرف الكبير).', (p) => p.has('pipe-reducer', 'big', 'gauge-spool', '*')),
      Step('Now the DN50 pipe on its stand fits the small end.', 'الحين أنبوب DN50 على ستانده يركب على الطرف الصغير.', (p) => p.has('pipe-reducer', 'small', 'pipe-support', '*')),
    ],
    check: const Check(
      'Why does every length of pipe get its own support?',
      'ليش كل أنبوب له ستاند خاص فيه؟',
      ['So the weight of pipe and water never hangs on the joints', 'To make the line look tidy', 'Because the stand is the earth connection'],
      ['عشان وزن الأنبوب والماي ما يتعلق على الوصلات', 'عشان الخط يطلع مرتب', 'لأن الستاند هو التأريض'],
      0,
      'Joints leak when they carry weight; supports carry it to the floor.',
      'الوصلات تهرّب إذا شالت وزن؛ الستاندات تنزّل الوزن للأرض.',
    ),
    resultEn: 'A DN100 line on stands with a pressure gauge, stepping down to DN50 through a reducer.',
    resultAr: 'خط DN100 على ستاندات مع ساعة ضغط، ينزل لـ DN50 عن طريق رديوسر.',
  ),
  Build(
    n: 7,
    en: 'Fan connection with a flexible hose and a butterfly valve',
    ar: 'توصيلة مروحة بهوز مرن ومحبس فراشة',
    teachesEn: 'A flexible hose stops vibration cracking the pipe; a butterfly valve throttles the flow.',
    teachesAr: 'الهوز المرن يمنع الاهتزاز يشق الأنبوب؛ ومحبس الفراشة ينظّم الدفق.',
    parts: const [('pipe-straight', null), ('flange-pair', null), ('flex-hose', null), ('butterfly-valve', null), ('pipe-bend-180', null)],
    steps: [
      Step('Place a pipe and weld a flange set on its end.', 'حط أنبوب والحم طقم فلنجة على طرفه.', (p) => p.has('pipe-straight', '*', 'flange-pair', 'neck')),
      Step('Bolt the butterfly valve to the flange face.', 'اربط محبس الفراشة بوجه الفلنجة.', (p) => p.has('flange-pair', 'face', 'butterfly-valve', '*')),
      Step('Bolt the flexible hose to the other side of the valve.', 'اربط الهوز المرن على الجهة الثانية من المحبس.', (p) => p.has('butterfly-valve', '*', 'flex-hose', '*')),
      Step('Add a U-bend at the far end of the pipe, to turn the line back.', 'ركّب كوع U في الطرف الثاني من الأنبوب عشان يرجّع الخط.', (p) => p.has('pipe-straight', '*', 'pipe-bend-180', '*')),
    ],
    check: const Check(
      'Why does the hose go between the valve and the fan, not anywhere on the line?',
      'ليش الهوز يكون بين المحبس والمروحة، مو في أي مكان على الخط؟',
      ['It must sit right at the vibrating machine to stop the shaking travelling down the pipe', 'Hoses are cheaper there', 'So the valve can be removed'],
      ['لازم يكون عند الماكينة اللي تهتز عشان يوقف الرجفة لا تمشي في الأنبوب', 'الهوز أرخص هناك', 'عشان المحبس ينشال'],
      0,
      'The hose absorbs the vibration at its source.',
      'الهوز يمتص الاهتزاز من مصدره.',
    ),
    resultEn: 'A flanged line with a butterfly valve and a flexible hose ready for the fan, turning back through a U-bend.',
    resultAr: 'خط بفلنجات ومحبس فراشة وهوز مرن جاهز للمروحة، ويرجع عن طريق كوع U.',
  ),
  Build(
    n: 8,
    en: 'Cooling-water pump set',
    ar: 'طقم مضخة ماي تبريد',
    teachesEn: 'Strainer before the pump, check valve after it, then an isolating valve: the order every pump set follows.',
    teachesAr: 'المصفاة قبل المضخة، ومحبس عدم الرجوع بعدها، وبعده محبس العزل: هذا ترتيب كل طقم مضخة.',
    parts: const [('centrifugal-pump', null), ('y-strainer', null), ('check-valve', null), ('gate-valve', null)],
    steps: [
      Step('Place the pump.', 'حط المضخة.', (p) => p.count('centrifugal-pump') >= 1),
      Step('Bolt the Y-strainer to the suction (the side opening).', 'اربط مصفاة Y على السحب (الفتحة الجانبية).', (p) => p.has('centrifugal-pump', 'suction', 'y-strainer', '*')),
      Step('Bolt the check valve to the discharge (the top opening).', 'اربط محبس عدم الرجوع على الطرد (الفتحة اللي فوق).', (p) => p.has('centrifugal-pump', 'discharge', 'check-valve', '*')),
      Step('Bolt the gate valve after the check valve.', 'اربط المحبس البوابي بعد محبس عدم الرجوع.', (p) => p.has('check-valve', '*', 'gate-valve', '*')),
    ],
    check: const Check(
      'Why does the check valve sit between the pump and the gate valve?',
      'ليش محبس عدم الرجوع بين المضخة والمحبس البوابي؟',
      ['So water can\'t run back and spin the pump backwards when it stops', 'To filter the water', 'To make the pump quieter'],
      ['عشان الماي ما يرجع ويلف المضخة بالعكس لما توقف', 'عشان يصفّي الماي', 'عشان المضخة يقل صوتها'],
      0,
      'Backflow can spin a stopped pump in reverse and damage it.',
      'الماي الراجع يقدر يلف المضخة الواقفة بالعكس ويخربها.',
    ),
    resultEn: 'A cooling-water pump with a Y-strainer on the suction, a check valve and a gate valve on the discharge.',
    resultAr: 'مضخة ماي تبريد مع مصفاة Y على السحب، ومحبس عدم رجوع ومحبس بوابي على الطرد.',
  ),
  Build(
    n: 9,
    en: 'Trench cover held open',
    ar: 'غطا خندق مفتوح ومثبّت',
    teachesEn: 'A cover held open needs a holder fixed at both ends: to the cover and to the frame.',
    teachesAr: 'الغطا المفتوح يحتاج ماسك مثبّت من الطرفين: في الغطا وفي الإطار.',
    parts: const [('concrete-trench', null), ('hinged-cover', 'stay')],
    steps: [
      Step('Place the concrete trench.', 'حط الخندق الخرساني.', (p) => p.count('concrete-trench') >= 1),
      Step('Place the hinged cover. Its panel (Specs) switches the holder: stay, closer arm or flat bar.', 'حط الغطا. من لوحته (المواصفات) تغيّر الماسك: ذراع تلسكوبي، ذراع باب، أو فلات بار.', (p) => p.a.parts.values.any((x) => x.partId == 'hinged-cover' && x.size != 'closed')),
      Step('Sit the cover\'s hinge on the trench edge.', 'ركّب مفصلات الغطا على حافة الخندق.', (p) => p.has('concrete-trench', 'edge', 'hinged-cover', 'hinge')),
    ],
    check: const Check(
      'What keeps an open cover from falling shut on someone?',
      'شنو يمنع الغطا المفتوح يطيح على أحد؟',
      ['A holder fixed at both ends: one end on the cover, one on the frame', 'The hinge alone', 'Leaning it on the wall'],
      ['ماسك مثبّت من الطرفين: طرف في الغطا وطرف في الإطار', 'المفصلات بروحها', 'نسنده على الجدار'],
      0,
      'A holder loose at one end is not a holder.',
      'الماسك اللي طرفه سايب مو ماسك.',
    ),
    resultEn: 'A concrete trench with a chequer-plate cover hinged on its edge, held open by a fixed holder.',
    resultAr: 'خندق خرساني عليه غطا بمفصلات على حافته، مفتوح وماسكه مثبّت.',
  ),
  Build(
    n: 10,
    en: 'Steel frame on anchor plates',
    ar: 'هيكل حديد على بيس بليت',
    teachesEn: 'Columns stand on bolted base plates, the beam sits on the column tops.',
    teachesAr: 'الأعمدة توقف على بيس بليت مربوط، والجسر يقعد على روس الأعمدة.',
    parts: const [('anchor-plate', null), ('anchor-plate', null), ('steel-column', null), ('steel-column', null), ('steel-beam', null)],
    steps: [
      // Built outwards from one column, so nothing has to close a loop.
      Step('Place a base plate and stand a column on it.', 'حط بيس بليت ووقّف عليه عمود.', (p) => p.has('steel-column', 'base', 'anchor-plate', 'top')),
      Step('Sit one end of the beam on the column top.', 'قعّد طرف الجسر على راس العمود.', (p) => p.has('steel-beam', '*', 'steel-column', 'top')),
      Step('Stand the second column under the beam\'s other end.', 'وقّف العمود الثاني تحت الطرف الثاني من الجسر.', (p) => p.has('steel-beam', 'seat-a', 'steel-column', 'top') && p.has('steel-beam', 'seat-b', 'steel-column', 'top')),
      Step('Put a base plate under the second column.', 'حط بيس بليت تحت العمود الثاني.', (p) => p.has('steel-column', 'base', 'anchor-plate', 'top', 2)),
    ],
    check: const Check(
      'Why do the columns stand on bolted plates, not straight on the floor?',
      'ليش الأعمدة توقف على بليت مربوط، مو على الأرض مباشرة؟',
      ['The anchor bolts stop the frame sliding or tipping', 'To raise the frame a little', 'So it\'s easier to paint'],
      ['براغي التثبيت تمنع الهيكل ينزلق أو يطيح', 'عشان يرتفع الهيكل شوي', 'عشان يسهل صبغه'],
      0,
      'A frame that can slide or tip is not a structure.',
      'الهيكل اللي يقدر ينزلق أو يطيح مو هيكل.',
    ),
    resultEn: 'A steel portal frame: two HEB200 columns on anchored base plates with a HEB200 beam across the top.',
    resultAr: 'هيكل حديد: عمودين HEB200 على بيس بليت مثبّت، وعليهم جسر HEB200.',
  ),
  Build(
    n: 11,
    en: 'Pot fume line to the scrubber',
    ar: 'خط أبخرة البوت للسكربر',
    teachesEn: 'Pot gas goes through a damper to the scrubber, and only clean gas leaves the stack.',
    teachesAr: 'غاز البوت يمر من الدامبر للسكربر، وبس الغاز النظيف يطلع من المدخنة.',
    parts: const [('reduction-pot', null), ('duct-damper', null), ('duct-straight', null), ('bag-filter', null), ('exhaust-stack', null)],
    steps: [
      Step('Place the reduction pot.', 'حط البوت.', (p) => p.count('reduction-pot') >= 1),
      Step('Join the damper to the pot\'s fume take-off.', 'اربط الدامبر على مخرج الأبخرة في البوت.', (p) => p.has('reduction-pot', 'fume', 'duct-damper', '*')),
      Step('Run a straight duct from the damper to the bag filter inlet.', 'مدّ دكت مستقيم من الدامبر لمدخل الفلتر.', (p) => p.has('duct-damper', '*', 'duct-straight', '*') && p.has('duct-straight', '*', 'bag-filter', 'inlet')),
      Step('Join the stack to the filter outlet.', 'اربط المدخنة على مخرج الفلتر.', (p) => p.has('bag-filter', 'outlet', 'exhaust-stack', 'inlet')),
    ],
    check: const Check(
      'Why does each pot\'s branch have its own damper?',
      'ليش كل فرع بوت له دامبر خاص؟',
      ['To balance the suction so every pot is drawn evenly', 'To stop the alumina', 'To cool the gas'],
      ['عشان يوازن السحب وكل بوت ينسحب بالتساوي', 'عشان يوقف الألومينا', 'عشان يبرّد الغاز'],
      0,
      'Without dampers the pots nearest the fan take all the suction.',
      'بدون دامبرات، البوتات القريبة من المروحة تاخذ كل السحب.',
    ),
    resultEn: 'A reduction pot\'s fume take-off through a damper and duct to a bag-filter scrubber, venting through a stack.',
    resultAr: 'مخرج أبخرة البوت يمر من دامبر ودكت لفلتر أكياس (سكربر)، ويطلع من مدخنة.',
  ),
  Build(
    n: 12,
    en: 'Lift a metal crucible',
    ar: 'رفع كروسبل المعدن',
    teachesEn: 'The hoist hangs from the crane, and the load hangs from the hoist: never straight from the crane.',
    teachesAr: 'الونش يتعلق في الكرين، والحمل يتعلق في الونش: أبد مو مباشرة في الكرين.',
    parts: const [('jib-crane', null), ('chain-hoist', null), ('crucible', null)],
    steps: [
      Step('Place the jib crane.', 'حط كرين الذراع.', (p) => p.count('jib-crane') >= 1),
      Step('Hang the chain hoist by its top hook from the crane trolley.', 'علّق الونش من خطافه الفوقاني في عربة الكرين.', (p) => p.has('jib-crane', 'eye', 'chain-hoist', 'top')),
      Step('Hook the crucible\'s bail onto the hoist\'s bottom hook.', 'علّق مقبض الكروسبل في خطاف الونش التحتاني.', (p) => p.has('chain-hoist', 'load', 'crucible', 'bail')),
    ],
    check: const Check(
      'What must be true before lifting a full crucible?',
      'شنو لازم قبل ما ترفع كروسبل مليان؟',
      ['The crane and hoist are rated above the crucible\'s full weight', 'The crucible is cold', 'Two hoists are used'],
      ['الكرين والونش حمولتهم أكبر من وزن الكروسبل وهو مليان', 'الكروسبل بارد', 'نستخدم ونشين'],
      0,
      'Every link in the lift must be rated for the full load.',
      'كل حلقة في الرفعة لازم تتحمل الحمل كامل.',
    ),
    resultEn: 'A jib crane with a chain hoist lifting a metal-tapping crucible by its bail.',
    resultAr: 'كرين ذراع عليه ونش يرفع كروسبل المعدن من مقبضه.',
  ),
];

// ---------- ticks, kept on the phone ----------
const _key = 'workshop.done';

Future<Set<int>> loadDone() async => ((await SharedPreferences.getInstance()).getStringList(_key) ?? const []).map(int.parse).toSet();

Future<void> markDone(int n) async {
  final prefs = await SharedPreferences.getInstance();
  final done = {...(prefs.getStringList(_key) ?? const <String>[]), '$n'};
  await prefs.setStringList(_key, done.toList()..sort());
}
