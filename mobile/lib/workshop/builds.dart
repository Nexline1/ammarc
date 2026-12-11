// The five guided builds from docs/workshop-plan.md §4. Each step is checked from the assembly itself (a join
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
];

// ---------- ticks, kept on the phone ----------
const _key = 'workshop.done';

Future<Set<int>> loadDone() async => ((await SharedPreferences.getInstance()).getStringList(_key) ?? const []).map(int.parse).toSet();

Future<void> markDone(int n) async {
  final prefs = await SharedPreferences.getInstance();
  final done = {...(prefs.getStringList(_key) ?? const <String>[]), '$n'};
  await prefs.setStringList(_key, done.toList()..sort());
}
