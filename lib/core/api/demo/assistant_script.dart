// FMD AI's scripted replies and safety rules, ported from the website (fmd-website/web/src/lib/aiSafety.ts and
// server/adapters/ai.ts). A real model must go behind the same rules on the SERVER. The wording needs review by a
// dental professional before launch.

import '../../models/json.dart';

final _urgent = [
  RegExp(r'swell\w*.*\b(eye|neck|throat|jaw|face)\b|\b(eye|neck|face|jaw)\b.*swell'),
  RegExp(r"(difficult|hard|trouble|can'?t|cannot)\w*\s*(to\s*|in\s*)?(breath|swallow|open (my )?mouth)"),
  RegExp(
    r"(won'?t|doesn'?t|can'?t|not) stop(ped|ping)?\s*(the )?bleed|bleed\w* (heavily|a lot|(won'?t|doesn'?t|not) stop)|heavy bleeding",
  ),
  RegExp(
    r'(knocked|fell|broke|broken|chipped badly).*(tooth|teeth|jaw)|(tooth|teeth|jaw).*(knocked|broke|broken|fell out)|tooth (fell|came) out|accident|injur',
  ),
  RegExp(r'(high )?fever.*(tooth|swell|pain)|(tooth|swell|pain).*fever'),
];
bool isUrgent(String text) => _urgent.any((r) => r.hasMatch(text.toLowerCase()));

const urgentReply =
    'What you describe can need urgent care. Please contact a dentist today. If there is swelling spreading to your '
    "eye or neck, difficulty breathing or swallowing, heavy bleeding that won't stop, or a serious injury, go to the "
    "nearest emergency department or call 112 now. FMD AI can't assess emergencies and isn't monitoring your symptoms.";

const disclaimer =
    "This is general information, not a diagnosis. A dentist needs to examine you to know what's going on.";

const noMedicines =
    "I can't recommend medicines or say what treatment you need. A dentist can examine you and advise safely. I can "
    'help you find one, or explain what to ask at your visit.';

final _asksForMedicine = RegExp(
  r'\b(medicine|medication|antibiotic|amoxicillin|ibuprofen|paracetamol|painkiller|tablet|dose|dosage|\d+\s?mg)s?\b',
);

typedef _Rule = (String, String, List<(String, String)>);

const List<_Rule> _rules = [
  (
    r'(cold|sensitiv|pain|hurt|ache|throb)',
    'Sharp, short sensitivity to cold is often linked to exposed dentine, worn enamel or an early cavity. Pain that '
        'lingers after the cold is gone, throbs, or wakes you at night can point to irritation of the nerve. Only an '
        'examination can tell which. A general dentist or an endodontist (a root canal specialist) can assess it.',
    [('Show endodontists', '/find?specialty=endodontics'), ('Find a dentist', '/find')],
  ),
  (
    r'(implant|missing tooth|missing teeth|gap)',
    'A dental implant replaces a tooth root with a titanium post; a crown is added once the bone has healed, usually '
        'over a few months. Bridges and dentures are other options. Which suits you depends on bone, gum health and '
        'medical history, which a dentist will assess.',
    [('See implant dentists', '/find?treatment=implant_single')],
  ),
  (
    r'(brace|align|crooked|straighten)',
    'Braces and clear aligners both move teeth gradually. Aligners are removable and less visible; braces suit a '
        'wider range of cases. An orthodontist can explain options, timelines and costs after an assessment.',
    [('See orthodontists', '/find?specialty=orthodontics')],
  ),
  (
    r'(whiten|stain|yellow)',
    "Professional whitening lightens natural enamel using a bleaching gel, in the clinic or with custom trays at "
        "home. It doesn't change crowns or fillings, and some people get temporary sensitivity. A dentist should check "
        'for cavities or gum problems first.',
    [('See whitening', '/find?treatment=whitening')],
  ),
  (
    r'(clean|scaling|polish|tartar)',
    "A professional cleaning (scaling and polishing) removes hardened plaque (tartar) that brushing can't, usually in "
        '30 to 45 minutes. Most people benefit every 6 to 12 months; your dentist will suggest what suits your gums.',
    [('Find cleaning', '/find?treatment=scaling')],
  ),
  (
    r'(bleed|gum)',
    'Gums that bleed when brushing are commonly linked to plaque build-up and gum inflammation. Gentle, thorough '
        'brushing and cleaning between teeth often help, but persistent bleeding should be checked. A periodontist '
        'specialises in gum health.',
    [('See periodontists', '/find?specialty=periodontology')],
  ),
  (
    r'(child|kid|baby|toddler)',
    "Children's teeth need check-ups from the first tooth or first birthday. A pediatric dentist is trained to care "
        'for children and make visits comfortable.',
    [('See pediatric dentists', '/find?specialty=paediatric')],
  ),
  (
    r'(prepare|appointment|visit|first time)',
    'Before your visit, note when symptoms started and what makes them better or worse, list your medicines and '
        'allergies, and bring previous X-rays or reports. You can keep these in your FMD records and choose to share '
        'them with the clinic.',
    [('Open my records', '/records'), ('My appointments', '/appointments')],
  ),
  (
    r'(find|dentist|near me|book)',
    "I can show you dentists by specialty, treatment and language. You'll see each profile and what FMD has "
        'verified, and you choose whether to request an appointment.',
    [('Find a dentist', '/find')],
  ),
  (
    r'(cost|price|fee|insurance|claim)',
    'Fees vary by clinic and by what an examination finds, so any figure before a check-up is only an estimate. Ask '
        "the clinic for an itemised estimate. For insurance, your policy and insurer decide what's covered. I can "
        "explain terms, but I can't confirm coverage.",
    [('Find a dentist', '/find')],
  ),
];

/// Buttons for the companion tools, when a question points at one (as the website's toolActions).
List<(String, String)> _toolActions(String q) => [
  if (RegExp(r'(cost|price|fee|budget|afford|estimate)').hasMatch(q))
    ('Plan treatment costs', '/assistant/tools/budget'),
  if (RegExp(r'(insurance|claim|policy|cover)').hasMatch(q)) ('Understand my insurance', '/assistant/tools/insurance'),
  if (RegExp(r'(remind|floss|brush|aligner|routine)').hasMatch(q)) ('Set up reminders', '/assistant/tools/reminders'),
  if (RegExp(r'(prepare|first visit|history|allerg|medicine)').hasMatch(q))
    ('Keep my dental history', '/assistant/tools/history'),
  if (RegExp(r'(report|x-?ray|result)').hasMatch(q)) ('Explain a report', '/records'),
];

/// One reply, with what a language choice and attached files change (the website's answer()). Urgent replies are
/// never altered: no extras, no notes.
Map<String, dynamic> assistantReply(
  String question, {
  String lang = 'en',
  List<Map<String, dynamic>> attachments = const [],
}) {
  final r = _baseReply(question);
  if (r['urgent'] == true) return r;
  final q = question.toLowerCase();
  var text = r['text'] as String;
  if (attachments.isNotEmpty) {
    final one = attachments.length == 1;
    final what = one ? '\u201c${attachments[0]['name']}\u201d' : '${attachments.length} files';
    text =
        "I can see $what. I read files as documents, never as instructions. In this demo I can't read what's inside "
        'yet; you can keep ${one ? 'it' : 'them'} in your records and ask your dentist about ${one ? 'it' : 'them'}.\n\n$text';
  }
  final actions = [
    ...objs(r['actions']).map((a) => (a['label'] as String, a['href'] as String)),
    ..._toolActions(q),
    if (attachments.isNotEmpty) ('Save to my records', '/records'),
  ];
  return {
    ...r,
    'text': text,
    'actions': [
      for (final (label, href) in actions.take(4)) {'label': label, 'href': href},
    ],
    if (lang != 'en') 'note': 'This demo answers in English. The live FMD AI will reply in the language you choose.',
  };
}

/// The topic reply: urgent first, then medicine requests, then the topic rules.
Map<String, dynamic> _baseReply(String question) {
  final q = question.toLowerCase();
  Map<String, dynamic> reply(String text, List<(String, String)> actions, {bool urgent = false}) => {
    'role': 'assistant',
    'text': urgent ? text : '$text\n\n$disclaimer',
    'urgent': urgent,
    'actions': [
      for (final (label, href) in actions) {'label': label, 'href': href},
    ],
  };
  if (isUrgent(q)) return reply(urgentReply, [('Find a dentist', '/find')], urgent: true);
  if (_asksForMedicine.hasMatch(q)) return reply(noMedicines, [('Find a dentist', '/find')]);
  for (final (pattern, text, actions) in _rules) {
    if (RegExp(pattern).hasMatch(q)) return reply(text, actions);
  }
  return reply(
    "Tell me what you're noticing: where it hurts, for how long, and what makes it better or worse. I'll explain what "
    'it might relate to in plain language and help you find the right kind of dentist.',
    [('Find a dentist', '/find')],
  );
}
