import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../ai_scoring/coordinator.dart';
import 'player_selection_page.dart';
import 'manage_players_page.dart';
import 'leaderboard_page.dart';

class MainMenuPage extends StatelessWidget {
  final Widget? themePicker;

  const MainMenuPage({super.key, this.themePicker});

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;

    // Smaller font size, clamped between 12 and 20
    final double fontSize = (screenWidth * 0.04).clamp(12, 20);

    // Fixed button size for all buttons
    final buttonWidth = screenWidth * 0.6; // 60% of screen width
    final buttonHeight = 50.0;

    final verticalSpacing = 16.0;
    final aiMode = AiConfig.environment().mode;

    return Scaffold(
      appBar: AppBar(actions: [
        if (aiMode != AiMode.dryRun)
          IconButton(
            tooltip: 'AI scoring',
            icon: Icon(aiMode == AiMode.assist
                ? Icons.auto_awesome
                : Icons.auto_awesome_outlined),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: const Text('AI scoring'),
                content: Text(aiMode == AiMode.assist
                    ? 'AI suggestions are checked during play. Open Add break to see whether a suggestion is available.'
                    : 'AI suggestions are unavailable in this build. You can still add breaks manually.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
        if (themePicker != null) themePicker!,
      ]),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: screenWidth * 0.11,
              child: SvgPicture.asset(
                'assets/pictures/app-logo.svg',
                fit: BoxFit.contain,
              ),
            ),
            SizedBox(height: verticalSpacing * 1.5),
            _buildMenuButton(
              context,
              text: 'Rated Match',
              fontSize: fontSize,
              width: buttonWidth,
              height: buttonHeight,
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlayerSelectionPage(isPractice: false),
                  ),
                );
              },
            ),
            SizedBox(height: verticalSpacing),
            _buildMenuButton(
              context,
              text: 'Practice',
              fontSize: fontSize,
              width: buttonWidth,
              height: buttonHeight,
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PlayerSelectionPage(isPractice: true),
                  ),
                );
              },
            ),
            SizedBox(height: verticalSpacing),
            _buildMenuButton(
              context,
              text: 'Manage Players',
              fontSize: fontSize,
              width: buttonWidth,
              height: buttonHeight,
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => ManagePlayersPage()),
                );
              },
            ),
            SizedBox(height: verticalSpacing),
            _buildMenuButton(
              context,
              text: 'Leaderboard',
              fontSize: fontSize,
              width: buttonWidth,
              height: buttonHeight,
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => LeaderboardPage()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenuButton(BuildContext context,
      {required String text,
      required double fontSize,
      required double width,
      required double height,
      required VoidCallback onPressed}) {
    return SizedBox(
      width: width,
      height: height,
      child: ElevatedButton(
        onPressed: onPressed,
        child: Text(
          text,
          style: TextStyle(fontSize: fontSize),
        ),
      ),
    );
  }
}
