import 'package:material_ui/material_ui.dart';

class ProjexiaDateField extends StatelessWidget {
  const ProjexiaDateField({
    super.key,
    required this.controller,
    required this.label,
    this.allowClear = true,
  });

  final TextEditingController controller;
  final String label;
  final bool allowClear;

  Future<void> _pickDate(BuildContext context) async {
    final existing = DateTime.tryParse(controller.text.trim());
    final now = DateUtils.dateOnly(DateTime.now());
    final initial = existing == null ? now : DateUtils.dateOnly(existing);
    final result = await showDialog<_DatePickResult>(
      context: context,
      builder: (context) => _DatePickerDialog(
        initialDate: initial,
        today: now,
        allowClear: allowClear,
      ),
    );
    if (result == null) return;
    controller.text = result.date == null ? '' : formatDate(result.date!);
  }

  static String formatDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    readOnly: true,
    onTap: () => _pickDate(context),
    decoration: InputDecoration(
      labelText: label,
      hintText: 'YYYY-MM-DD',
      prefixIcon: const Icon(Icons.calendar_today_outlined),
      suffixIcon: IconButton(
        tooltip: 'Choose $label',
        icon: const Icon(Icons.event_outlined),
        onPressed: () => _pickDate(context),
      ),
    ),
    validator: (value) {
      if (value == null || value.isEmpty) return null;
      final parsed = DateTime.tryParse(value);
      if (parsed == null || formatDate(parsed) != value) {
        return 'Choose a valid date';
      }
      return null;
    },
  );
}

class _DatePickResult {
  const _DatePickResult(this.date);

  final DateTime? date;
}

class _DatePickerDialog extends StatefulWidget {
  const _DatePickerDialog({
    required this.initialDate,
    required this.today,
    required this.allowClear,
  });

  final DateTime initialDate;
  final DateTime today;
  final bool allowClear;

  @override
  State<_DatePickerDialog> createState() => _DatePickerDialogState();
}

class _DatePickerDialogState extends State<_DatePickerDialog> {
  late DateTime _displayedMonth = widget.initialDate;

  void _changeMonth(int offset) {
    setState(() {
      _displayedMonth = DateTime(
        _displayedMonth.year,
        _displayedMonth.month + offset,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final safeInitial = widget.initialDate.isBefore(DateTime(1900))
        ? DateTime(1900)
        : widget.initialDate.isAfter(DateTime(2100, 12, 31))
        ? DateTime(2100, 12, 31)
        : widget.initialDate;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous month',
                    onPressed: () => _changeMonth(-1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      '${_monthName(_displayedMonth.month)} ${_displayedMonth.year}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next month',
                    onPressed: () => _changeMonth(1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              CalendarDatePicker(
                initialDate: safeInitial,
                firstDate: DateTime(1900),
                lastDate: DateTime(2100, 12, 31),
                currentDate: widget.today,
                initialCalendarMode: DatePickerMode.day,
                onDisplayedMonthChanged: (value) =>
                    setState(() => _displayedMonth = value),
                onDateChanged: (value) => Navigator.pop(
                  context,
                  _DatePickResult(DateUtils.dateOnly(value)),
                ),
              ),
              Row(
                children: [
                  if (widget.allowClear)
                    TextButton(
                      onPressed: () =>
                          Navigator.pop(context, const _DatePickResult(null)),
                      child: const Text('Clear'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, _DatePickResult(widget.today)),
                    child: Text(
                      'Today',
                      style: TextStyle(color: scheme.primary),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _monthName(int month) => const [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ][month - 1];
}
