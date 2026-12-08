import 'package:flutter/material.dart';

// The color behind a card while swiping: red with a bin (delete, from the
// right) or the main color with a pen (edit, from the left).
class SwipeBackground extends StatelessWidget {
  const SwipeBackground({super.key, required this.isDelete});

  final bool isDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      alignment: isDelete
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      decoration: BoxDecoration(
        color: isDelete ? colors.error : colors.primary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        isDelete ? Icons.delete_outline : Icons.edit_outlined,
        color: isDelete ? colors.onError : colors.onPrimary,
      ),
    );
  }
}
