import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/equipment.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../common/equipment_glyph.dart';
import '../common/keep_screen_on.dart';
import '../detail/recipes_section.dart';
import 'brew_timer.dart';

/// Full-screen view of one recipe, readable while brewing. The coffee is
/// shown as compact context; tapping it opens the coffee sheet.
class RecipeScreen extends ConsumerWidget {
  const RecipeScreen({super.key, required this.recipeId});
  final int recipeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(recipeDetailProvider(recipeId));
    return data.when(
      skipLoadingOnReload: true,
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(), body: Center(child: Text('$e'))),
      data: (d) => d == null
          ? Scaffold(
              appBar: AppBar(),
              body: EmptyState(icon: Icons.menu_book_outlined, title: l10n.recipeNotFound),
            )
          : KeepScreenOn(child: _RecipeView(recipe: d.$1, detail: d.$2)),
    );
  }
}

class _RecipeView extends ConsumerStatefulWidget {
  const _RecipeView({required this.recipe, required this.detail});
  final Recipe recipe;
  final CoffeeDetail detail;

  @override
  ConsumerState<_RecipeView> createState() => _RecipeViewState();
}

class _RecipeViewState extends ConsumerState<_RecipeView> {
  final _values = GlobalKey();

  Recipe get recipe => widget.recipe;
  CoffeeDetail get detail => widget.detail;

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(l10n.deleteRecipeAsk),
        content: Text(l10n.deleteRecipeForInfo(detail.coffee.name, recipe.title)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(l10n.delete)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    context.pop(); // leave first so l10n.recipeNotFound never flashes
    await repo.deleteRecipe(recipe.id!);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final equipment = detail.equipment[recipe.equipmentId];
    final repo = ref.read(repositoryProvider);
    final shown = [
      for (final p in equipment?.params ?? const <EquipmentParam>[])
        if (recipe.values[p.key] != null && '${recipe.values[p.key]}'.isNotEmpty) p,
    ];
    final pour = RecipePour.of(recipe, equipment);
    final marks = brewMarks(recipe, equipment);
    final others = [for (final r in detail.recipes) if (r.id != recipe.id) r];

    return Scaffold(
      appBar: AppBar(
        title: Text(recipe.title),
        actions: [
          IconButton(
            tooltip: recipe.isFavorite ? l10n.removeFromFavourites : l10n.markAsFavourite,
            icon: Icon(recipe.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: recipe.isFavorite ? AppTheme.favoriteColor(context) : null),
            onPressed: () => repo.saveRecipe(recipe.copy()..isFavorite = !recipe.isFavorite),
          ),
          IconButton(
            tooltip: l10n.edit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final result =
                  await showRecipeEditor(context, coffeeId: recipe.coffeeId, existing: recipe);
              if (result == 'delete' && context.mounted) {
                final repo = ref.read(repositoryProvider);
                context.pop();
                await repo.deleteRecipe(recipe.id!);
              }
            },
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'duplicate') {
                showRecipeEditor(context,
                    coffeeId: recipe.coffeeId,
                    existing: recipe.copy()
                      ..id = null
                      ..isFavorite = false
                      ..name = [recipe.name, l10n.copySuffix].whereType<String>().join(' '));
              } else if (v == 'delete') {
                _delete(context);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'duplicate', child: Text(l10n.duplicate)),
              PopupMenuItem(value: 'delete', child: Text(l10n.deleteRecipe)),
            ],
          ),
        ],
      ),
      // The page goes on under the timer.
      extendBody: true,
      bottomNavigationBar: marks.isEmpty
          ? null
          : BrewTimerBar(
              key: ValueKey(recipe.id),
              marks: marks,
              isShot: equipment!.type == EquipmentType.espressoMachine,
              values: _values,
            ),
      body: Builder(
        builder: (context) => ListView(
          padding: EdgeInsets.fromLTRB(
              20, 8, 20, marks.isEmpty ? 40 : MediaQuery.paddingOf(context).bottom),
          children: [
            _CoffeeContext(detail: detail),

            // ------------------------------------------------- equipment + values
            SectionLabel(equipment?.name ?? l10n.equipment,
                trailing: equipmentGlyph(equipment?.type,
                    size: 20, color: scheme.primary)),
            if ((equipment?.grinder ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(l10n.grinderNamed(equipment!.grinder!), style: t.bodyMedium),
              ),
            if (shown.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l10n.noSettingsTapEdit, style: t.bodyMedium),
                ),
              )
            else
              _ValuesCard(key: _values, recipe: recipe, params: shown, pour: pour),

            // ------------------------------------------------- result
            if (recipe.rating != null || (recipe.notes ?? '').isNotEmpty) ...[
              SectionLabel(l10n.result),
              if (recipe.rating != null)
                Row(children: [
                  RatingStars(rating: recipe.rating, size: 26),
                  const SizedBox(width: 10),
                  Text(decimalText(recipe.rating!, 1), style: t.titleLarge),
                ]),
              if ((recipe.notes ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(recipe.notes!,
                      style: t.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
                ),
            ],

            // ------------------------------------------------- other recipes
            if (others.isNotEmpty) ...[
              SectionLabel(l10n.otherRecipes),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final o in others)
                  ActionChip(
                    avatar: equipmentGlyph(detail.equipment[o.equipmentId]?.type,
                        fallback: Icons.coffee,
                        size: 18),
                    label: Text('${detail.equipment[o.equipmentId]?.name ?? ''} · ${o.title}'),
                    onPressed: () => context.pushReplacement('/recipe/${o.id}'),
                  ),
              ]),
            ],
            const SizedBox(height: 16),
            Text(withDay(l10n.updatedOn(DateFormat.yMMMd().format(recipe.updatedAt))),
                style: t.bodySmall?.copyWith(color: scheme.outline)),
          ],
        ),
      ),
    );
  }
}

/// Compact coffee header: only what matters when brewing.
class _CoffeeContext extends StatelessWidget {
  const _CoffeeContext({required this.detail});
  final CoffeeDetail detail;

  @override
  Widget build(BuildContext context) {
    final c = detail.coffee;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final origin = c.origins
        .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
        .join(', ');
    final traits = [
      if (c.roastLevel != null) c.roastLevel!.roastLabel,
      ?c.processLabel,
    ].join(' · ');

    // Freshness: roast date of the most recent purchase that has one.
    DateTime? roasted;
    for (final p in detail.purchases) {
      if (p.roastDate != null) {
        roasted = p.roastDate;
        break;
      }
    }
    final days = roasted == null ? null : DateTime.now().difference(roasted).inDays;
    final freshness = freshnessOfCurrent(detail);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/coffee/${c.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CoffeeThumb(coffee: c, size: 64, radius: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text([c.displayRoaster, if (origin.isNotEmpty) origin].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                if (traits.isNotEmpty || c.scaScore != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    if (traits.isNotEmpty)
                      Flexible(child: Text(traits, style: t.bodySmall)),
                    if (c.scaScore != null) ...[
                      const SizedBox(width: 8),
                      ScaBadge(score: c.scaScore!),
                    ],
                  ]),
                ],
                if (freshness != null) ...[
                  const SizedBox(height: 6),
                  FreshnessBadge(freshness: freshness),
                ] else if (roasted != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    Icon(Icons.local_fire_department_outlined, size: 16, color: scheme.primary),
                    const SizedBox(width: 4),
                    Text(
                      '${withDay(l10n.roastedOn(DateFormat.MMMd().format(roasted)))} · '
                      '${days == 0 ? l10n.today.toLowerCase() : l10n.daysAgo(days!).toLowerCase()}',
                      style: t.bodySmall?.copyWith(color: scheme.primary),
                    ),
                  ]),
                ],
              ]),
            ),
            Icon(Icons.chevron_right, color: scheme.outline),
          ]),
        ),
      ),
    );
  }
}

/// The coffee that goes in and what comes out (or the water), and their ratio.
class RecipePour {
  RecipePour._(this.from, this.to, this.ratio);
  final EquipmentParam from;
  final EquipmentParam to;
  final double ratio;

  /// "1:2", "1:2.5", "1:17".
  String get ratioText {
    final digits = ratio >= 10 || (ratio * 10).round() % 10 == 0 ? 0 : 1;
    return '1:${decimalText(ratio, digits)}';
  }

  static RecipePour? of(Recipe r, Equipment? e) {
    final from = e?.param('dose'), to = e?.param('yield') ?? e?.param('water');
    if (from == null || to == null) return null;
    final a = r.values[from.key], b = r.values[to.key];
    if (a is! num || b is! num || a <= 0 || b <= 0) return null;
    return RecipePour._(from, to, b / a);
  }
}

/// The values of a recipe: the coffee and the water first and large, the rest
/// under them.
class _ValuesCard extends StatelessWidget {
  const _ValuesCard({super.key, required this.recipe, required this.params, required this.pour});
  final Recipe recipe;
  final List<EquipmentParam> params;
  final RecipePour? pour;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final pour = this.pour;
    Widget cell(EquipmentParam p, {bool big = false}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(children: [
              // Smaller rather than its unit on another line.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(p.format(recipe.values[p.key]),
                    // Already large: both amounts keep the same size.
                    textScaler:
                        big ? MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2) : null,
                    style: big
                        ? t.headlineMedium?.copyWith(fontSize: 32, height: 1.2)
                        : t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 2),
              Text(p.title,
                  textAlign: TextAlign.center,
                  style: (big ? t.bodyMedium : t.bodySmall)
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ]),
          ),
        );
    final others = [
      for (final p in params)
        if (p != pour?.from && p != pour?.to) p,
    ];
    // What is written in words needs the whole width.
    final rest = [for (final p in others) if (p.kind != ParamKind.text) p];
    final written = [for (final p in others) if (p.kind == ParamKind.text) p];
    final line = Divider(height: 1, color: scheme.outlineVariant);
    Widget card(int per) => Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Column(children: [
          if (pour != null) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 20, 0, 18),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                cell(pour.from, big: true),
                Column(children: [
                  SizedBox(
                    height: 38,
                    child: Icon(Icons.arrow_forward, size: 22, color: scheme.primary),
                  ),
                  const SizedBox(height: 2),
                  Text(pour.ratioText,
                      style: t.titleSmall
                          ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700)),
                ]),
                cell(pour.to, big: true),
              ]),
            ),
            if (rest.isNotEmpty) line,
          ],
          for (var i = 0; i < rest.length; i += per) ...[
            if (i > 0) line,
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var j = i; j < i + per && j < rest.length; j++) ...[
                    if (j > i) VerticalDivider(width: 1, color: scheme.outlineVariant),
                    cell(rest[j]),
                  ],
                ]),
              ),
            ),
          ],
          if (written.isNotEmpty) ...[
            if (pour != null || rest.isNotEmpty) line,
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 14),
              child: Column(children: [
                for (final p in written)
                  RecipeValueRow(param: p, value: recipe.values[p.key], large: true),
              ]),
            ),
          ],
        ]),
      ),
    );
    return LayoutBuilder(builder: (context, box) {
      // Three to a row while their names fit; two and two rather than 3 + 1.
      final wide = box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 275;
      return card(wide && rest.length != 2 && rest.length != 4 ? 3 : 2);
    });
  }
}
