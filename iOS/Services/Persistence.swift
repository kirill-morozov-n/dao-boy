import CoreData
import Foundation
import RingsCore

/// Core Data store of computed days (spec: "Хранение данных — CoreData") and daily self-ratings.
/// The model is built in code: DayRecord(dayStart, metrics JSON, updatedAt), SelfRating(dayStart, value).
final class Persistence {
    static let shared = Persistence()

    let container: NSPersistentContainer

    init(inMemory: Bool = false) {
        container = NSPersistentContainer(name: "Rings", managedObjectModel: Self.model)
        if inMemory {
            container.persistentStoreDescriptions.first?.url = URL(fileURLWithPath: "/dev/null")
        }
        container.loadPersistentStores { _, error in
            if let error { print("Core Data failed: \(error)") }
        }
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
    }

    private static let model: NSManagedObjectModel = {
        func attribute(_ name: String, _ type: NSAttributeType, optional: Bool = false) -> NSAttributeDescription {
            let a = NSAttributeDescription()
            a.name = name
            a.attributeType = type
            a.isOptional = optional
            return a
        }
        let day = NSEntityDescription()
        day.name = "DayRecord"
        day.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        day.properties = [attribute("dayStart", .dateAttributeType), attribute("metrics", .binaryDataAttributeType),
                          attribute("updatedAt", .dateAttributeType)]
        day.uniquenessConstraints = [["dayStart"]]

        let rating = NSEntityDescription()
        rating.name = "SelfRating"
        rating.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        rating.properties = [attribute("dayStart", .dateAttributeType), attribute("value", .integer16AttributeType),
                             attribute("updatedAt", .dateAttributeType)]
        rating.uniquenessConstraints = [["dayStart"]]

        let model = NSManagedObjectModel()
        model.entities = [day, rating]
        return model
    }()

    private var context: NSManagedObjectContext { container.viewContext }

    // MARK: Days

    func save(_ metrics: DayMetrics) {
        guard let data = try? JSONEncoder.rings.encode(metrics) else { return }
        let object = fetch("DayRecord", dayStart: metrics.dayStart) ?? NSEntityDescription.insertNewObject(forEntityName: "DayRecord", into: context)
        object.setValue(metrics.dayStart, forKey: "dayStart")
        object.setValue(data, forKey: "metrics")
        object.setValue(Date(), forKey: "updatedAt")
        commit()
    }

    func metrics(for dayStart: Date) -> DayMetrics? {
        guard let data = fetch("DayRecord", dayStart: dayStart)?.value(forKey: "metrics") as? Data else { return nil }
        return try? JSONDecoder.rings.decode(DayMetrics.self, from: data)
    }

    /// Days in `from…to` (inclusive), oldest first.
    func metrics(from: Date, to: Date) -> [DayMetrics] {
        let request = NSFetchRequest<NSManagedObject>(entityName: "DayRecord")
        request.predicate = NSPredicate(format: "dayStart >= %@ AND dayStart <= %@", from as NSDate, to as NSDate)
        request.sortDescriptors = [NSSortDescriptor(key: "dayStart", ascending: true)]
        let objects = (try? context.fetch(request)) ?? []
        return objects.compactMap { object in
            (object.value(forKey: "metrics") as? Data).flatMap { try? JSONDecoder.rings.decode(DayMetrics.self, from: $0) }
        }
    }

    // MARK: Self-rating («самочувствие», spec: user input)

    func rating(for dayStart: Date) -> Int? {
        (fetch("SelfRating", dayStart: dayStart)?.value(forKey: "value") as? Int16).map(Int.init)
    }

    func setRating(_ value: Int?, for dayStart: Date) {
        if let value {
            let object = fetch("SelfRating", dayStart: dayStart) ?? NSEntityDescription.insertNewObject(forEntityName: "SelfRating", into: context)
            object.setValue(dayStart, forKey: "dayStart")
            object.setValue(Int16(value), forKey: "value")
            object.setValue(Date(), forKey: "updatedAt")
        } else if let object = fetch("SelfRating", dayStart: dayStart) {
            context.delete(object)
        }
        commit()
    }

    func deleteAll() {
        for entity in ["DayRecord", "SelfRating"] {
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            for object in (try? context.fetch(request)) ?? [] { context.delete(object) }
        }
        commit()
    }

    private func fetch(_ entity: String, dayStart: Date) -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        request.predicate = NSPredicate(format: "dayStart == %@", dayStart as NSDate)
        request.fetchLimit = 1
        return try? context.fetch(request).first
    }

    private func commit() {
        guard context.hasChanges else { return }
        do { try context.save() } catch { context.rollback() }
    }
}
