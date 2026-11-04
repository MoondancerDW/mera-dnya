import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../domain/nutrition.dart';
import '../domain/records.dart';
import '../state.dart';
import 'ui.dart';

const _zones = [
  'Талия',
  'Живот',
  'Бёдра',
  'Грудь',
  'Под грудью',
  'Шея',
  'Бицепс · левый',
  'Бицепс · правый',
  'Предплечье · левое',
  'Предплечье · правое',
  'Бедро · левое',
  'Бедро · правое',
  'Икра · левая',
  'Икра · правая',
];

enum _ProgressPeriod {
  day('День', 1),
  week('7 дней', 7),
  month('30 дней', 30),
  quarter('90 дней', 90),
  year('365 дней', 365),
  all('Всё время', null);

  const _ProgressPeriod(this.label, this.days);
  final String label;
  final int? days;

  DateTime? firstDay(DateTime now) =>
      days == null ? null : shiftDay(now, 1 - days!);
}

class ProgressPage extends ConsumerStatefulWidget {
  const ProgressPage({super.key});
  @override
  ConsumerState<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends ConsumerState<ProgressPage> {
  bool body = false;
  String zone = _zones.first;
  _ProgressPeriod period = _ProgressPeriod.all;

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      const PageHeading('Прогресс', 'МЕРА ДНЯ'),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
            value: false,
            label: Text('Вес'),
            icon: Icon(Icons.monitor_weight_outlined),
          ),
          ButtonSegment(
            value: true,
            label: Text('Замеры'),
            icon: Icon(Icons.straighten),
          ),
        ],
        selected: {body},
        onSelectionChanged: (selection) =>
            setState(() => body = selection.single),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: body ? () => _measurement(context) : () => _weight(context),
        icon: const Icon(Icons.add),
        label: Text(body ? 'Записать замеры' : 'Записать вес'),
      ),
      const SectionTitle('Период'),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          for (final option in _ProgressPeriod.values)
            ChoiceChip(
              label: Text(option.label),
              selected: period == option,
              onSelected: (_) => setState(() => period = option),
            ),
        ],
      ),
      SectionTitle(body ? 'Изменения по зонам' : 'Динамика веса'),
      body
          ? asyncContent(ref.watch(measurementsProvider), _body)
          : asyncContent(ref.watch(weightsProvider), _weights),
    ],
  );

  Widget _body(List<BodyMeasurement> records) {
    if (records.isEmpty) {
      return const Panel(
        child: Text('Добавьте замеры, чтобы увидеть историю по зонам.'),
      );
    }
    final zones = {...records.map((r) => r.zone)}.toList()..sort();
    final selected = zones.contains(zone) ? zone : zones.first;
    final first = period.firstDay(DateTime.now());
    final firstKey = first == null ? null : dayKey(first);
    final filtered = records
        .where(
          (r) =>
              r.zone == selected &&
              (firstKey == null || r.day.compareTo(firstKey) >= 0),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(selected),
          initialValue: selected,
          decoration: const InputDecoration(labelText: 'Зона'),
          items: [
            for (final item in zones)
              DropdownMenuItem(value: item, child: Text(item)),
          ],
          onChanged: (value) => setState(() => zone = value!),
        ),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          const Panel(
            child: Text('За выбранный период в этой зоне замеров нет.'),
          )
        else ...[
          _Trend([
            for (final r in filtered.reversed)
              (DateTime.parse(r.day), r.centimeters),
          ], 'см'),
          const SectionTitle('История'),
        ],
        for (var i = 0; i < filtered.length; i++)
          ListTile(
            title: Text('${quantity(filtered[i].centimeters)} см'),
            subtitle: Text(
              [
                shortDate(DateTime.parse(filtered[i].day)),
                if (i + 1 < filtered.length)
                  _delta(
                    filtered[i].centimeters - filtered[i + 1].centimeters,
                    'см',
                  ),
                if (filtered[i].note.isNotEmpty) filtered[i].note,
              ].join(' · '),
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _measurement(context, filtered[i]),
          ),
      ],
    );
  }

  Widget _weights(List<WeightEntry> records) {
    if (records.isEmpty) {
      return const Panel(
        child: Text('Добавьте вес, чтобы увидеть историю и график.'),
      );
    }
    final target = ref.watch(profileProvider).value?.targetWeight;
    final start = records.last.weight;
    final current = records.first.weight;
    final now = DateTime.now();
    final recent = shiftDay(now, -6);
    final first = period.firstDay(now);
    final filtered = first == null
        ? records
        : records.where((r) => !r.at.isBefore(first)).toList();
    final grouped = <String, List<int>>{};
    for (final item in records.where(
      (r) => !r.at.isBefore(recent) && !r.at.isAfter(now),
    )) {
      (grouped[dayKey(item.at)] ??= []).add(item.weight);
    }
    final daily = grouped.values.map(_average).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${quantity(current)} кг',
                style: Theme.of(context).textTheme.displaySmall,
              ),
              Text('С начала · ${_delta(current - start, 'кг')}'),
              if (target != null) Text('Цель · ${quantity(target)} кг'),
              if (daily.isNotEmpty)
                Text(
                  'Среднее за 7 дней · ${quantity(_average(daily))} кг · ${daily.length} дн. с данными',
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (filtered.isEmpty)
          const Panel(child: Text('За выбранный период записей веса нет.'))
        else ...[
          _Trend([for (final r in filtered.reversed) (r.at, r.weight)], 'кг'),
          const SectionTitle('История'),
        ],
        for (final r in filtered)
          ListTile(
            title: Text('${quantity(r.weight)} кг'),
            subtitle: Text(DateFormat('dd.MM.yyyy · HH:mm').format(r.at)),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _weight(context, r),
          ),
      ],
    );
  }

  Future<void> _weight(BuildContext context, [WeightEntry? entry]) async {
    final result = await showForm<_Reading>(
      context,
      (_) => _ReadingEditor(weight: entry),
    );
    if (result == null || !context.mounted) return;
    final store = ref.read(storeProvider);
    if (await persist(
      context,
      () => result.delete
          ? store.removeWeight(entry!.id)
          : store.saveWeight(result.at, result.value, id: entry?.id),
    )) {
      ref.invalidate(weightsProvider);
    }
  }

  Future<void> _measurement(
    BuildContext context, [
    BodyMeasurement? entry,
  ]) async {
    final store = ref.read(storeProvider);
    if (entry == null) {
      final result = await showForm<_Measurements>(
        context,
        (_) => const _MeasurementEditor(),
      );
      if (result == null || !context.mounted) return;
      if (await persist(
        context,
        () => store.saveMeasurements(
          dayKey(result.at),
          result.values,
          result.note,
        ),
      )) {
        ref.invalidate(measurementsProvider);
        if (mounted) setState(() => zone = result.values.keys.first);
      }
      return;
    }
    final result = await showForm<_Reading>(
      context,
      (_) => _ReadingEditor(body: entry),
    );
    if (result == null || !context.mounted) return;
    if (await persist(
      context,
      () => result.delete
          ? store.removeMeasurement(entry.id)
          : store.updateMeasurement(
              entry.id,
              dayKey(result.at),
              result.value,
              result.note,
            ),
    )) {
      ref.invalidate(measurementsProvider);
    }
  }
}

int _average(List<int> values) =>
    roundedRatio(values.reduce((a, b) => a + b), 1, values.length);

String _delta(int change, String unit) =>
    '${change < 0
        ? '−'
        : change > 0
        ? '+'
        : ''}${quantity(change.abs())} $unit';

typedef _Reading = ({DateTime at, int value, String note, bool delete});
typedef _Measurements = ({DateTime at, Map<String, int> values, String note});

class _ReadingEditor extends StatefulWidget {
  const _ReadingEditor({this.weight, this.body});
  final WeightEntry? weight;
  final BodyMeasurement? body;
  @override
  State<_ReadingEditor> createState() => _ReadingEditorState();
}

class _ReadingEditorState extends State<_ReadingEditor> {
  final key = GlobalKey<FormState>();
  late DateTime at =
      widget.weight?.at ??
      (widget.body == null ? DateTime.now() : DateTime.parse(widget.body!.day));
  late final amount = TextEditingController(text: _initial);
  late final note = TextEditingController(text: widget.body?.note);
  String get _initial {
    final value = widget.weight?.weight ?? widget.body?.centimeters;
    return value == null ? '' : quantity(value, decimals: 6);
  }

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: widget.body?.zone ?? 'Запись веса',
    formKey: key,
    children: [
      NumberField(
        amount,
        widget.body == null ? 'Вес' : 'Окружность',
        min: 1,
        max: widget.body == null ? 700 : 500,
        suffix: widget.body == null ? 'кг' : 'см',
      ),
      Wrap(
        spacing: 8,
        children: [
          ActionChip(
            label: Text(shortDate(at)),
            avatar: const Icon(Icons.calendar_month, size: 17),
            onPressed: () async {
              final date = await pickDate(context, at);
              if (date != null && mounted) {
                setState(() {
                  at = DateTime(
                    date.year,
                    date.month,
                    date.day,
                    at.hour,
                    at.minute,
                  );
                });
              }
            },
          ),
          if (widget.body == null)
            ActionChip(
              label: Text(DateFormat('HH:mm').format(at)),
              avatar: const Icon(Icons.schedule, size: 17),
              onPressed: () async {
                final time = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(at),
                );
                if (time != null && mounted) {
                  setState(() {
                    at = DateTime(
                      at.year,
                      at.month,
                      at.day,
                      time.hour,
                      time.minute,
                    );
                  });
                }
              },
            ),
        ],
      ),
      if (widget.body != null)
        TextFormField(
          controller: note,
          decoration: const InputDecoration(labelText: 'Заметка'),
          maxLength: 200,
        ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: () {
          if (key.currentState!.validate()) {
            Navigator.pop(context, (
              at: at,
              value: parseQuantity(amount.text)!,
              note: note.text.trim(),
              delete: false,
            ));
          }
        },
        child: Text(widget.body == null ? 'Сохранить вес' : 'Сохранить замер'),
      ),
      if (widget.weight != null || widget.body != null)
        TextButton(
          onPressed: () async {
            if (await confirmDelete(
                  context,
                  'Запись будет удалена из истории.',
                ) &&
                context.mounted) {
              Navigator.pop(context, (
                at: at,
                value: 0,
                note: '',
                delete: true,
              ));
            }
          },
          child: const Text('Удалить'),
        ),
    ],
  );
}

class _MeasurementEditor extends StatefulWidget {
  const _MeasurementEditor();
  @override
  State<_MeasurementEditor> createState() => _MeasurementEditorState();
}

class _MeasurementEditorState extends State<_MeasurementEditor> {
  final key = GlobalKey<FormState>();
  final values = {for (final zone in _zones) zone: TextEditingController()};
  final custom = TextEditingController();
  final customValue = TextEditingController();
  final note = TextEditingController();
  DateTime date = DateTime.now();
  String? error;

  @override
  void dispose() {
    for (final c in [...values.values, custom, customValue, note]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Замеры тела',
    formKey: key,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: ActionChip(
          label: Text(shortDate(date)),
          avatar: const Icon(Icons.calendar_month, size: 17),
          onPressed: () async {
            final selected = await pickDate(context, date);
            if (selected != null && mounted) setState(() => date = selected);
          },
        ),
      ),
      const SizedBox(height: 8),
      for (final entry in values.entries)
        NumberField(
          entry.value,
          entry.key,
          min: 1,
          max: 500,
          requiredValue: false,
          suffix: 'см',
        ),
      TextFormField(
        controller: custom,
        decoration: const InputDecoration(labelText: 'Своя зона'),
        maxLength: 50,
      ),
      NumberField(
        customValue,
        'Замер своей зоны',
        min: 1,
        max: 500,
        requiredValue: false,
        suffix: 'см',
      ),
      TextFormField(
        controller: note,
        decoration: const InputDecoration(labelText: 'Заметка'),
        maxLength: 200,
      ),
      if (error != null)
        Text(
          error!,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      FilledButton(
        onPressed: () {
          if (!key.currentState!.validate()) return;
          final extra = custom.text.trim();
          final extraAmount = parseQuantity(customValue.text);
          final collected = {
            for (final e in values.entries) e.key: ?parseQuantity(e.value.text),
          };
          if (extra.isEmpty != (extraAmount == null) ||
              _zones.contains(extra)) {
            setState(
              () => error = 'Для своей зоны нужны новое название и значение.',
            );
            return;
          }
          if (extraAmount != null) collected[extra] = extraAmount;
          if (collected.isEmpty) {
            setState(() => error = 'Введите хотя бы один замер.');
            return;
          }
          Navigator.pop(context, (
            at: date,
            values: collected,
            note: note.text.trim(),
          ));
        },
        child: const Text('Сохранить замеры'),
      ),
    ],
  );
}

class _Trend extends StatelessWidget {
  const _Trend(this.points, this.unit);
  final List<(DateTime, int)> points;
  final String unit;
  @override
  Widget build(BuildContext context) {
    final min = points.map((p) => p.$2).reduce(math.min);
    final max = points.map((p) => p.$2).reduce(math.max);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${quantity(min)}–${quantity(max)} $unit',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 104,
            child: CustomPaint(
              painter: _TrendPainter(
                points,
                Theme.of(context).colorScheme.primary,
                min,
                max,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(shortDate(points.first.$1)),
              if (points.length > 1) Text(shortDate(points.last.$1)),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.points, this.color, this.min, this.max);
  final List<(DateTime, int)> points;
  final Color color;
  final int min;
  final int max;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - 8;
    final h = size.height - 8;
    final grid = Paint()..color = color.withValues(alpha: .18);
    for (final f in [0.0, .5, 1.0]) {
      canvas.drawLine(Offset(4, 4 + h * f), Offset(w + 4, 4 + h * f), grid);
    }
    final start = points.first.$1.millisecondsSinceEpoch;
    final span = points.last.$1.millisecondsSinceEpoch - start;
    final offsets = [
      for (final p in points)
        Offset(
          4 +
              w *
                  (span == 0
                      ? .5
                      : (p.$1.millisecondsSinceEpoch - start) / span),
          4 + h * (min == max ? .5 : (max - p.$2) / (max - min)),
        ),
    ];
    final line = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..color = color;
    for (var i = 1; i < offsets.length; i++) {
      canvas.drawLine(offsets[i - 1], offsets[i], line);
    }
    for (final p in offsets) {
      canvas.drawCircle(p, 3, dot);
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.points != points || old.color != color;
}
