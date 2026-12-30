import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:audioplayers/audioplayers.dart';
import 'player.dart';
import '../ai_scoring/coordinator.dart';
import '../ai_scoring/client.dart';

final AudioPlayer _audioPlayer = AudioPlayer();

class ScoreboardPage extends StatefulWidget {
  final String player1Name;
  final String player2Name;
  final bool isPractice;
  final AiCoordinator? observer;

  const ScoreboardPage({
    required this.player1Name,
    required this.player2Name,
    this.isPractice = false,
    this.observer,
    Key? key,
  }) : super(key: key);

  @override
  _ScoreboardPageState createState() => _ScoreboardPageState();
}

class _ScoreAction {
  final Player player;
  final String? entryId;
  final bool startsGroup;
  final int previousScore;
  final int previousMaxBreakFrame;
  final int previousMaxBreakSession;
  final int previousCumulativeMaxBreak;
  final List<int> previousLastBreaks;

  _ScoreAction({
    required this.player,
    this.entryId,
    this.startsGroup = false,
    required this.previousScore,
    required this.previousMaxBreakFrame,
    required this.previousMaxBreakSession,
    required this.previousCumulativeMaxBreak,
    required this.previousLastBreaks,
  });
}

class _ScoreboardPageState extends State<ScoreboardPage> {
  late AiCoordinator _observer;
  final Map<Player, InputAttempt> _groups = {};
  final Map<Player, int> _groupStart = {};
  final Map<Player, String> _lastEntry = {};
  late Player player1;
  late Player player2;

  // History for undo: last score change only
  final List<_ScoreAction> _history = [];

  @override
  void initState() {
    super.initState();
    player1 = Player(1, widget.player1Name);
    player2 = Player(2, widget.player2Name);
    _observer = widget.observer ?? createObserver();
    player1.onBreakFinalized = (_) => _commitGroup(player1);
    player2.onBreakFinalized = (_) => _commitGroup(player2);
    _observer.start();
    _loadPlayerStats();
  }

  Future<void> _loadPlayerStats() async {
    final prefs = await SharedPreferences.getInstance();
    await player1.loadStats(prefs);
    await player2.loadStats(prefs);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    player1.finalizeAddBreak(() {});
    player2.finalizeAddBreak(() {});
    _observer.stop();
    player1.dispose();
    player2.dispose();
    super.dispose();
  }

  Future<bool> _onWillPop() async {
    final exit = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Confirm Exit'),
            content: Text(
                'Are you sure you want to exit? Your progress will be lost.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text('Exit'),
              ),
            ],
          ),
        ) ??
        false;
    if (exit) {
      _finalizeGroups();
      _observer.stop();
    }
    return exit;
  }

  Future<void> _confirmEndFrameAndStartNew() async {
    final frameWinner = player1.score > player2.score
        ? player1.name
        : player2.score > player1.score
            ? player2.name
            : 'Draw';

    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        final media = MediaQuery.of(context);
        final isCompactLandscape =
            media.size.width > media.size.height && media.size.width < 700;

        return AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          title: Text(
            'End frame and start new?',
            style: TextStyle(
              fontSize: isCompactLandscape ? 24 : 32,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isCompactLandscape ? 420 : 520,
              maxHeight: media.size.height * 0.7,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Please confirm the frame summary before starting a new one.',
                    style: TextStyle(fontSize: isCompactLandscape ? 16 : 18),
                  ),
                  const SizedBox(height: 12),
                  Text('${player1.name}: ${player1.score}'),
                  Text('${player2.name}: ${player2.score}'),
                  const SizedBox(height: 8),
                  Text('${player1.name} max break: ${player1.maxBreakFrame}'),
                  Text('${player2.name} max break: ${player2.maxBreakFrame}'),
                  const SizedBox(height: 8),
                  Text(
                    'Frame winner: $frameWinner',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Confirm'),
            ),
          ],
        );
      },
    );

    if (result != true || !mounted) return;

    _finalizeGroups();
    _observer.newFrame();
    _lastEntry.clear();
    await _audioPlayer.play(AssetSource('sounds/frame_end.mp3'));
    if (!mounted) return;
    setState(() {
      _updatePlayerFrameStats();

      _history.clear();

      player1.score = 0;
      player2.score = 0;
      player1.maxBreakFrame = 0;
      player2.maxBreakFrame = 0;

      player1.cancelPendingTimers();
      player2.cancelPendingTimers();
    });
  }

  void _pushHistory(Player player,
      {String? entryId, bool startsGroup = false}) {
    _history.add(
      _ScoreAction(
        player: player,
        entryId: entryId,
        startsGroup: startsGroup,
        previousScore: player.score,
        previousMaxBreakFrame: player.maxBreakFrame,
        previousMaxBreakSession: player.maxBreakSession,
        previousCumulativeMaxBreak: player.cumulativeMaxBreak,
        previousLastBreaks: List<int>.from(player.lastBreaks),
      ),
    );
  }

  void _undoLastActionFor(Player player) {
    if (_history.isEmpty) return;

    // Find the last action for this specific player
    final actionIndex = _history.lastIndexWhere((a) => a.player == player);
    if (actionIndex == -1) {
      return; // no history for this player
    }

    final last = _history.removeAt(actionIndex);
    final wasPending = last.startsGroup && _groups.containsKey(player);
    if (wasPending) {
      _groups.remove(player);
      _groupStart.remove(player);
    }
    if (!wasPending)
      _observer.correction(
          last.entryId, last.previousScore, last.previousScore - player.score,
          undo: true);

    setState(() {
      last.player.score = last.previousScore;
      last.player.maxBreakFrame = last.previousMaxBreakFrame;
      last.player.maxBreakSession = last.previousMaxBreakSession;
      last.player.cumulativeMaxBreak = last.previousCumulativeMaxBreak;

      last.player.lastBreaks
        ..clear()
        ..addAll(last.previousLastBreaks);

      // Also cancel any blinking/timers for this player
      if (wasPending || !_groups.containsKey(player))
        last.player.cancelPendingTimers();
    });
  }

  void _updatePlayerFrameStats() async {
    final breakWinner =
        player1.maxBreakFrame > player2.maxBreakFrame ? player1 : player2;
    final breakLoser = breakWinner == player1 ? player2 : player1;

    Player? frameWinner;
    Player? frameLoser;

    if (player1.score > player2.score) {
      player1.matchWins++;
      player1.totalFramesWon++;
      player2.totalFramesLost++;
      frameWinner = player1;
      frameLoser = player2;
    } else if (player2.score > player1.score) {
      player2.matchWins++;
      player2.totalFramesWon++;
      player1.totalFramesLost++;
      frameWinner = player2;
      frameLoser = player1;
    }

    if (frameWinner != null && frameLoser != null) {
      if (!widget.isPractice) {
        final swing = frameRatingSwing(frameWinner.rating, frameLoser.rating);
        frameWinner.rating += swing;
        frameLoser.rating -= swing;
      }
    }

    if (!widget.isPractice) {
      if (player1.maxBreakFrame > player1.cumulativeMaxBreak) {
        player1.cumulativeMaxBreak = player1.maxBreakFrame;
      }
      if (player2.maxBreakFrame > player2.cumulativeMaxBreak) {
        player2.cumulativeMaxBreak = player2.maxBreakFrame;
      }

      if (player1.maxBreakFrame != player2.maxBreakFrame) {
        breakWinner.rating += 2;
        breakLoser.rating -= 1;
      }

      player1.rating = player1.rating.clamp(1000, 3000);
      player2.rating = player2.rating.clamp(1000, 3000);

      final prefs = await SharedPreferences.getInstance();
      await player1.saveStats(prefs);
      await player2.saveStats(prefs);
    }
  }

  void _commitGroup(Player player) {
    final attempt = _groups.remove(player);
    final start = _groupStart.remove(player);
    if (attempt == null || start == null) return;
    _observer.commit(attempt, attempt.submitted, player.score - start);
    _lastEntry[player] = attempt.entryId;
  }

  void _finalizeGroups() {
    player1.finalizeAddBreak(() {
      if (mounted) setState(() {});
    });
    player2.finalizeAddBreak(() {
      if (mounted) setState(() {});
    });
  }

  void openScoreInput(Player player, bool isUpdate) async {
    _finalizeGroups();
    final attempt = isUpdate ? _observer.freeze() : null;
    final points = await showDialog<int>(
      context: context,
      builder: (context) => PointDialog(
        playerName: player.name,
        isUpdate: isUpdate,
        observer: _observer,
        attempt: attempt,
      ),
    );
    if (points != null && mounted) {
      final before = player.score;
      setState(() {
        _pushHistory(player,
            entryId: isUpdate && points >= 0
                ? attempt?.entryId
                : _lastEntry[player]);
        if (!isUpdate) {
          player.setScoreWithBreak(points, isUpdate, () => setState(() {}));
        } else {
          player.updateScoreWithBreak(points, () => setState(() {}));
        }
      });
      if (isUpdate && points >= 0) {
        _observer.commit(attempt!, points, player.score - before);
        _lastEntry[player] = attempt.entryId;
      } else {
        _observer.correction(_lastEntry[player], points, player.score - before);
      }
    }
  }

  void _addPoint(Player player) {
    setState(() {
      if (!player.hasPendingBreak) {
        final other = player == player1 ? player2 : player1;
        other.finalizeAddBreak(() => setState(() {}));
        final attempt = _observer.freeze();
        _groups[player] = attempt;
        _groupStart[player] = player.score;
        _pushHistory(player, entryId: attempt.entryId, startsGroup: true);
      }
      _groups[player]?.submitted++;
      player.updateScoreByButton(1, () => setState(() {}));
    });
  }

  Widget _playerCard(Player player, {required double scoreSize}) {
    final other = player == player1 ? player2 : player1;
    final canUndo = _history.any((action) => action.player == player);
    final colors = Theme.of(context).colorScheme;
    final recentBreaks = player.lastBreaks.isEmpty
        ? '—'
        : player.lastBreaks.reversed.join('  ·  ');
    final allTimeBest = widget.isPractice
        ? player.cumulativeMaxBreak
        : max(player.cumulativeMaxBreak, player.maxBreakSession);

    return Material(
      color: colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(
          color: player.score > other.score
              ? colors.primary
              : colors.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(width: 48),
                Expanded(
                  child: Text(
                    '${player.name} (${player.rating})',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 23,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Edit score for ${player.name}',
                  onPressed: () => openScoreInput(player, false),
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
            Semantics(
              button: true,
              label: '${player.name}, ${player.score} points. Add break',
              child: InkWell(
                onTap: () => openScoreInput(player, true),
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ExcludeSemantics(
                      child: Opacity(
                        opacity: player.showScore ? 1 : 0,
                        child: Text(
                          '${player.score}',
                          style: TextStyle(
                            color: colors.onSurface,
                            fontSize: scoreSize,
                            height: 1.05,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text('Last 5 breaks · $recentBreaks',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14)),
            const SizedBox(height: 6),
            Text(
              'Best break · Frame ${player.maxBreakFrame}'
              '  ·  Session ${player.maxBreakSession}'
              '  ·  All-time $allTimeBest',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                FilledButton(
                  onPressed: () => openScoreInput(player, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(112, 48),
                  ),
                  child: const Text('Add break'),
                ),
                OutlinedButton(
                  onPressed: () => _addPoint(player),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: const Text('+1'),
                ),
                IconButton(
                  onPressed: canUndo ? () => _undoLastActionFor(player) : null,
                  tooltip: 'Undo last for ${player.name}',
                  icon: const Icon(Icons.undo),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final frame = player1.matchWins + player2.matchWins + 1;
    final mode = widget.isPractice ? 'Practice' : 'Rated match';
    final colors = Theme.of(context).colorScheme;
    final difference = (player1.score - player2.score).abs();
    final leader = player1.score > player2.score ? player1 : player2;
    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide = constraints.maxWidth > constraints.maxHeight &&
                  constraints.maxWidth >= 540;
              final padding = constraints.maxHeight < 450 ? 12.0 : 24.0;
              final scoreSize = sideBySide
                  ? (constraints.maxHeight * 0.21).clamp(54.0, 140.0).toDouble()
                  : 72.0;
              final cards = [
                _playerCard(player1, scoreSize: scoreSize),
                _playerCard(player2, scoreSize: scoreSize),
              ];
              return SingleChildScrollView(
                padding: EdgeInsets.all(padding),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: max(0.0, constraints.maxHeight - 2 * padding),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1200),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$mode · Frame $frame',
                              style: TextStyle(
                                color: colors.onSurface,
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                              )),
                          const SizedBox(height: 4),
                          Text(
                            'Frames won · ${player1.matchWins}–${player2.matchWins}',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            difference == 0
                                ? 'Scores tied'
                                : '${leader.name} leads by $difference ${difference == 1 ? 'point' : 'points'}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: difference == 0
                                  ? colors.onSurfaceVariant
                                  : colors.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (sideBySide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: cards[0]),
                                const SizedBox(width: 16),
                                Expanded(child: cards[1]),
                              ],
                            )
                          else ...[
                            SizedBox(width: double.infinity, child: cards[0]),
                            const SizedBox(height: 12),
                            SizedBox(width: double.infinity, child: cards[1]),
                          ],
                          const SizedBox(height: 12),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: difference == 0
                                    ? colors.outlineVariant
                                    : colors.primary,
                              ),
                            ),
                            onPressed: player1.score == player2.score
                                ? null
                                : _confirmEndFrameAndStartNew,
                            child: const Text('Finish frame'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class PointDialog extends StatefulWidget {
  final String playerName;
  final bool isUpdate;
  final AiCoordinator? observer;
  final InputAttempt? attempt;
  const PointDialog({
    super.key,
    required this.playerName,
    required this.isUpdate,
    this.observer,
    this.attempt,
  });
  @override
  _PointDialogState createState() => _PointDialogState();
}

class _PointDialogState extends State<PointDialog> {
  final TextEditingController _controller = TextEditingController();
  Timer? _availabilityTimer;
  @override
  void initState() {
    super.initState();
    if (widget.attempt?.prediction != null && widget.observer?.assist == true) {
      _availabilityTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  int? get _points => int.tryParse(_controller.text.trim());

  void _submit() {
    final value = _points;
    if (value != null) {
      Navigator.pop(context, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final attempt = widget.attempt;
    final canSuggest = attempt != null &&
        !attempt.selected &&
        widget.observer?.canSuggest(attempt) == true;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      scrollable: true,
      title: Text(widget.isUpdate
          ? 'Add break for ${widget.playerName}'
          : 'Edit score for ${widget.playerName}'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              onChanged: (_) => setState(() {
                if (attempt?.selected == true) attempt!.edited = true;
              }),
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              autofocus: true,
              style: const TextStyle(fontSize: 30),
              decoration: InputDecoration(
                labelText: widget.isUpdate ? 'Break points' : 'Frame score',
                border: const OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
            ),
            if (widget.isUpdate &&
                widget.observer?.config.mode != AiMode.dryRun)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: canSuggest
                    ? ActionChip(
                        avatar: const Icon(Icons.auto_awesome, size: 16),
                        label: Text('Use AI suggestion · ${attempt.points}'),
                        onPressed: () {
                          if (widget.observer?.canSuggest(attempt) != true) {
                            return;
                          }
                          setState(() {
                            attempt.selected = true;
                            attempt.edited = false;
                            final points = '${attempt.points}';
                            _controller.value = TextEditingValue(
                              text: points,
                              selection: TextSelection.collapsed(
                                offset: points.length,
                              ),
                            );
                          });
                        },
                      )
                    : attempt?.selected == true
                        ? Text('Filled from AI · Edit before saving',
                            style: TextStyle(color: colors.onSurfaceVariant))
                        : Row(
                            children: [
                              Icon(Icons.auto_awesome_outlined,
                                  size: 16, color: colors.onSurfaceVariant),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text('AI suggestion unavailable',
                                    style: TextStyle(
                                        color: colors.onSurfaceVariant)),
                              ),
                            ],
                          ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _points == null ? null : _submit,
          child: Text(widget.isUpdate ? 'Add points' : 'Save score'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _availabilityTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }
}
