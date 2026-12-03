import 'package:flutter/foundation.dart';

/// Kategori riwayat aktivitas.
enum ActivityCategory {
  all(id: 'all', label: 'Semua'),
  sensor(id: 'sensor', label: 'Sensor'),
  pump(id: 'pump', label: 'Pompa'),
  warn(id: 'warn', label: 'Peringatan'),
  system(id: 'system', label: 'Sistem');

  final String id;
  final String label;

  const ActivityCategory({required this.id, required this.label});
}

/// Model catatan riwayat aktivitas sistem hidroponik.
@immutable
class ActivityItem {
  final String id;
  final DateTime timestamp;
  final ActivityCategory category;
  final String title;
  final String description;
  final String formattedValue; // Contoh: '29,4 °C · 68%', '1,42 L/min', 'RAW 912 ADC'
  final bool isSimulated;

  const ActivityItem({
    required this.id,
    required this.timestamp,
    required this.category,
    required this.title,
    required this.description,
    this.formattedValue = '',
    this.isSimulated = true,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'timestamp': timestamp.toIso8601String(),
      'category': category.id,
      'title': title,
      'description': description,
      'formattedValue': formattedValue,
      'isSimulated': isSimulated,
    };
  }

  factory ActivityItem.fromJson(Map<String, dynamic> json) {
    return ActivityItem(
      id: json['id'] as String? ?? UniqueKey().toString(),
      timestamp: DateTime.tryParse(json['timestamp'] ?? '') ?? DateTime.now(),
      category: ActivityCategory.values.firstWhere(
        (c) => c.id == json['category'],
        orElse: () => ActivityCategory.sensor,
      ),
      title: json['title'] as String? ?? '',
      description: json['description'] as String? ?? '',
      formattedValue: json['formattedValue'] as String? ?? '',
      isSimulated: json['isSimulated'] as bool? ?? true,
    );
  }
}

