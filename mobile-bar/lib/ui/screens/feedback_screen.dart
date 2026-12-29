// Guest feedback (061): the quiet words guests leave after a visit. Private to this place —
// nobody else ever reads them — and anonymous unless the guest chose to give their name.
// Reply in a sentence; they see it in their app. A word is never rewarded and never
// public, so what's here is what people actually thought.
import 'package:flutter/material.dart';

import '../../data/backend.dart';
import '../../data/models.dart';
import '../../data/prefs.dart';
import '../theme.dart';
import '../widgets/bits.dart';
import '../widgets/common.dart';
import '../widgets/page.dart';

const _feelingTone = {'loved': Tone.good, 'good': Tone.info, 'okay': Tone.wait, 'not_great': Tone.late};

class FeedbackScreen extends StatefulWidget {
  final Venue venue;
  const FeedbackScreen({super.key, required this.venue});
  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  int _days = 30;

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final v = widget.venue;
    return Scaffold(
      body: Ambient(
        child: ScrollPage(
          title: 'Guest feedback',
          subtitle: v.name,
          back: true,
          tabBar: false,
          onRefresh: () async => feedbackRev.bump(),
          children: [
            Wrap(spacing: S.s, runSpacing: S.s, children: [
              for (final d in const [7, 30, 90]) BdChip('Last $d days', active: _days == d, onTap: () => setState(() => _days = d)),
            ]),
            const SizedBox(height: S.l),
            Loader<List<GuestFeedback>>(
              cacheKey: 'feedback:${v.id}:$_days',
              deps: _days,
              load: () => Backend.i.feedback(v.id, days: _days),
              refresh: feedbackRev,
              retry: true,
              builder: (context, list, loading) {
                if (list == null) return const Skeleton(height: 180);
                if (list.isEmpty) {
                  return EmptyNote('No feedback in the last $_days days. Guests who booked, ordered from a table or had a visit punched can tell you how it went — privately.', icon: Ph.chatCircle);
                }
                final counts = {for (final k in feelingWord.keys) k: list.where((f) => f.feeling == k).length};
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // How it's going, at a glance: four counts, each with its word.
                  Wrap(spacing: S.s, runSpacing: S.s, children: [
                    for (final e in counts.entries) ToneTag('${feelingWord[e.key]} · ${e.value}', _feelingTone[e.key] ?? Tone.calm),
                  ]),
                  const SizedBox(height: S.l),
                  Group(children: [for (final f in list) _FeedbackTile(f: f)]),
                ]);
              },
            ),
            const SizedBox(height: S.m),
            Text('Only this place sees these. A guest is named only if they chose to be; nobody is ever rewarded for writing one.', style: T.caption(bd)),
          ],
        ),
      ),
    );
  }
}

class _FeedbackTile extends StatelessWidget {
  final GuestFeedback f;
  const _FeedbackTile({required this.f});

  @override
  Widget build(BuildContext context) {
    final bd = context.bd;
    final when = _ago(f.createdAt);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          ToneTag(feelingWord[f.feeling] ?? f.feeling, _feelingTone[f.feeling] ?? Tone.calm),
          const SizedBox(width: S.s),
          Expanded(child: Text('${f.fromName ?? 'A guest'} · $when', style: T.caption(bd), maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (f.reply == null) TextAction('Reply', accent: true, onTap: () => _reply(context)),
        ]),
        if (f.note != null) Padding(padding: const EdgeInsets.only(top: S.s), child: Text(f.note!, style: T.body(bd))),
        if (f.reply != null)
          Padding(
            padding: const EdgeInsets.only(top: S.s, left: S.m),
            child: Text('You replied: ${f.reply}', style: T.sans(bd, size: 14, color: bd.muted, height: 1.45)),
          ),
      ]),
    );
  }

  Future<void> _reply(BuildContext context) async {
    final ctl = TextEditingController();
    await showBdSheet<void>(context, title: 'Reply', builder: (ctx) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('They see it in their brewdiary app, next to what they wrote.', style: T.bodyMuted(ctx.bd)),
        const SizedBox(height: S.m),
        LineField(controller: ctl, label: 'Your reply', hint: 'Thank you — glad the window table worked out.', maxLines: 3, maxLength: 400, autofocus: true, caps: TextCapitalization.sentences),
        const SizedBox(height: S.l),
        BdButton('Send reply', onTap: () async {
          final ok = await runAction(ctx, () => Backend.i.replyFeedback(f.id, ctl.text), done: 'Reply sent.');
          if (ok && ctx.mounted) Navigator.pop(ctx);
        }),
      ]);
    });
    ctl.dispose();
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 60) return '${d.inMinutes.clamp(1, 59)}m ago';
    if (d.inHours < 24) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }
}
