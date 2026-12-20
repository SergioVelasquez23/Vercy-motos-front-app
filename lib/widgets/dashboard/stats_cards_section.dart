import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import 'stat_card.dart';
import '../common/animaciones.dart';

class StatCardData {
  final String title;
  final String value;
  final String objective;
  final int percentage;
  final Color color;
  final String? periodo;

  const StatCardData({
    required this.title,
    required this.value,
    required this.objective,
    required this.percentage,
    required this.color,
    this.periodo,
  });
}

class StatsCardsSection extends StatelessWidget {
  final List<StatCardData> cards;
  final void Function(String periodo, String title)? onEditObjective;

  const StatsCardsSection({
    super.key,
    required this.cards,
    this.onEditObjective,
  });

  /// La tarjeta [i], entrando escalonada (una tras otra) la primera vez que se dibuja.
  Widget _tarjeta(int i) => EntradaSuave(
        indice: i,
        child: StatCard(
          title: cards[i].title,
          value: cards[i].value,
          objective: cards[i].objective,
          percentage: cards[i].percentage,
          color: cards[i].color,
          periodo: cards[i].periodo,
          onEditObjective: onEditObjective,
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (context.isMobile) {
      return Column(
        children: [
          for (int i = 0; i < cards.length; i++) ...[
            if (i > 0) SizedBox(height: AppTheme.spacingMedium),
            _tarjeta(i),
          ],
        ],
      );
    }

    // Tablet/Desktop: 2 cards per row
    final rows = <Widget>[];
    for (int i = 0; i < cards.length; i += 2) {
      if (rows.isNotEmpty) rows.add(SizedBox(height: AppTheme.spacingLarge));
      final rowCards = <Widget>[];
      rowCards.add(
        Expanded(
          child: _tarjeta(i),
        ),
      );
      if (i + 1 < cards.length) {
        rowCards.add(
          SizedBox(
            width: context.isTablet
                ? AppTheme.spacingMedium
                : AppTheme.spacingLarge,
          ),
        );
        rowCards.add(
          Expanded(
            child: _tarjeta(i + 1),
          ),
        );
      }
      rows.add(Row(children: rowCards));
    }

    return Column(children: rows);
  }
}
