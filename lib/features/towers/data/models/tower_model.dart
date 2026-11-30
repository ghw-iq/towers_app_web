class TowerModel {
  const TowerModel({this.id, required this.name});

  final int? id;
  final String name;

  factory TowerModel.fromMap(Map<String, Object?> map) {
    return TowerModel(id: map['id'] as int?, name: map['name'] as String);
  }

  Map<String, Object?> toMap() {
    return {if (id != null) 'id': id, 'name': name};
  }
}
