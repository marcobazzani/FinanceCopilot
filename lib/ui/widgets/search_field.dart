import 'package:flutter/material.dart';

/// The search box above a list: a magnifier, [hintText], and a clear button
/// once something is typed. [onChanged] runs on every change, clearing
/// included; the owner rebuilds this box with it, which shows or hides the
/// clear button.
class SearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;

  const SearchField({super.key, required this.controller, required this.hintText, required this.onChanged});

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    decoration: InputDecoration(
      hintText: hintText,
      prefixIcon: const Icon(Icons.search),
      border: const OutlineInputBorder(),
      isDense: true,
      suffixIcon: controller.text.isNotEmpty
          ? IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            )
          : null,
    ),
    onChanged: onChanged,
  );
}
