import Foundation

struct OperatorGroup: Identifiable {
  let id: String
  let name: String
  let rarity: Int
  let skins: [Model]
  let enemy: Bool
  var local: Bool { skins.contains { $0.remote == nil } }
  static func groups(_ list: [Model]) -> [OperatorGroup] {
    var unique = [Model]()
    var seen = [String: Int]()
    for m in list.sorted(by: { $0.id < $1.id }) {
      if let key = m.digest, let index = seen[key] {
        var aliases = unique[index].aliases ?? []
        aliases += [m.name, m.folder.lastPathComponent, m.id, m.english ?? ""].filter {
          !$0.isEmpty
        }
        unique[index].aliases = aliases
      } else {
        if let key = m.digest { seen[key] = unique.count }
        unique.append(m)
      }
    }
    let grouped = Dictionary(grouping: unique) { model in
      model.kind == "Operator" ? "operator/" + (model.character ?? model.name) : model.id
    }
    return grouped.map { key, members in
      let skins = members.sorted {
        if $0.standard != $1.standard { return $0.standard == true }
        return $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name
      }
      let first = skins[0]
      return OperatorGroup(
        id: key, name: first.character ?? first.name, rarity: first.rarity ?? 0,
        skins: skins, enemy: first.kind == "Enemy")
    }.sorted {
      if $0.enemy != $1.enemy { return !$0.enemy }
      if $0.rarity != $1.rarity { return $0.rarity > $1.rarity }
      return $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
  }
  func matches(_ filter: String, query: String) -> Bool {
    switch filter {
    case "已下载": if !local { return false }
    case "干员": if skins[0].kind != "Operator" { return false }
    case "有时装": if skins.count < 2 { return false }
    case "六星": if rarity != 6 { return false }
    case "五星": if rarity != 5 { return false }
    case "敌方单位": if !enemy { return false }
    default: break
    }
    return query.isEmpty
      || skins.contains { model in
        model.detail.localizedCaseInsensitiveContains(query)
          || model.folder.lastPathComponent.localizedCaseInsensitiveContains(query)
          || (model.english ?? "").localizedCaseInsensitiveContains(query)
          || model.atlas.lastPathComponent.localizedCaseInsensitiveContains(query)
      }
  }
}
