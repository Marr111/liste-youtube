import 'package:flutter/material.dart';

const listIconChoices = <String, IconData>{
  'play_circle': Icons.play_circle_outline,
  'code': Icons.code,
  'music_note': Icons.music_note,
  'restaurant': Icons.restaurant,
  'fitness_center': Icons.fitness_center,
  'memory': Icons.memory,
};

class ListIdentityIcon extends StatelessWidget {
  const ListIdentityIcon({
    super.key,
    required this.colorValue,
    required this.iconValue,
    this.radius,
  });

  final Object? colorValue;
  final String? iconValue;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final color = listColorFor(colorValue);
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withValues(alpha: 0.15),
      foregroundColor: color,
      child: Icon(
        listIconFor(iconValue),
        size: radius == null ? null : radius! * 1.25,
      ),
    );
  }
}

Color listColorFor(Object? value) {
  if (value is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) {
    return const Color(0xFF536B8E);
  }
  return Color(int.parse(value.substring(1), radix: 16) | 0xFF000000);
}

IconData listIconFor(String? value) =>
    listIconChoices[value] ?? Icons.play_circle_outline;
