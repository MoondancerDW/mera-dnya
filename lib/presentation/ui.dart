import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../domain/nutrition.dart';

ThemeData meraTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff3c654b),
        brightness: brightness,
      ).copyWith(
        primary: dark ? const Color(0xffb8dbb5) : const Color(0xff294f36),
        surface: dark ? const Color(0xff171d18) : const Color(0xfff7f7ef),
        surfaceContainerLow: dark
            ? const Color(0xff212922)
            : const Color(0xfffefef8),
        surfaceContainer: dark
            ? const Color(0xff29332b)
            : const Color(0xffecf0e5),
        secondaryContainer: dark
            ? const Color(0xff354b39)
            : const Color(0xffdbe8cf),
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surfaceContainerLow,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceContainer,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    textTheme: const TextTheme(
      displaySmall: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -1.7),
      headlineMedium: TextStyle(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.9,
      ),
      titleLarge: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.4),
      titleMedium: TextStyle(fontWeight: FontWeight.w700),
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: children,
        ),
      ),
    ),
  );
}

class PageHeading extends StatelessWidget {
  const PageHeading(this.title, this.subtitle, {super.key, this.trailing});
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subtitle,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(title, style: theme.textTheme.headlineMedium),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: padding, child: child),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.titleLarge),
        ),
        ?trailing,
      ],
    ),
  );
}

Widget asyncContent<T>(AsyncValue<T> value, Widget Function(T) builder) =>
    value.when(
      data: builder,
      error: (error, stack) => const Panel(
        child: Text('Не удалось прочитать данные. Откройте экран снова.'),
      ),
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      ),
    );

String longDate(DateTime date) => DateFormat('EEE, d MMMM', 'ru').format(date);
String shortDate(DateTime date) => DateFormat('dd.MM.yyyy').format(date);

Future<DateTime?> pickDate(
  BuildContext context,
  DateTime date, {
  bool future = false,
}) => showDatePicker(
  context: context,
  initialDate: date,
  firstDate: DateTime(1900),
  lastDate: future ? DateTime(2100) : DateTime.now(),
);

Future<bool> persist(BuildContext context, Future<void> Function() save) async {
  try {
    await save();
    return true;
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось сохранить данные.')),
      );
    }
    return false;
  }
}

class NumberField extends StatelessWidget {
  const NumberField(
    this.controller,
    this.label, {
    super.key,
    this.requiredValue = true,
    this.min = 0,
    this.max = maxInput,
    this.suffix,
    this.whole = false,
  });
  final TextEditingController controller;
  final String label;
  final bool requiredValue;
  final int min;
  final int max;
  final String? suffix;
  final bool whole;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: !whole),
      decoration: InputDecoration(labelText: label, suffixText: suffix),
      validator: (text) {
        if (text == null || text.trim().isEmpty) {
          return requiredValue ? 'Введите значение' : null;
        }
        final amount = parseQuantity(text);
        if (amount == null ||
            amount < min * precision ||
            amount > max * precision ||
            (whole && amount % precision != 0)) {
          return whole
              ? 'Целое число от $min до $max'
              : 'Число от $min до $max';
        }
        return null;
      },
    ),
  );
}

class FormSheet extends StatelessWidget {
  const FormSheet({
    super.key,
    required this.title,
    required this.formKey,
    required this.children,
  });
  final String title;
  final GlobalKey<FormState> formKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}

Future<T?> showForm<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: builder,
    );

Future<bool> confirmDelete(BuildContext context, String description) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить запись?'),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    ) ??
    false;

String nutrientAmount(int? value, Nutrient nutrient) => value == null
    ? 'Нет данных'
    : '${quantity(value, decimals: nutrient == Nutrient.energy ? 0 : 2)} ${nutrient.unit}';
