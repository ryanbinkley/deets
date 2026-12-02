# iCloud schema

`schema.ckdb` describes the CloudKit record types SwiftData uses for Deets' models, in CloudKit's
schema language.

TestFlight and App Store builds sync through CloudKit's **Production** environment, which only
accepts record types and fields that already exist there. The **CloudKit schema** workflow
(`.github/workflows/cloudkit-schema.yml`) loads this file into the **Development** environment;
then **Deploy Schema Changes** in the CloudKit Console copies it to Production.

How SwiftData (Core Data) maps a model to CloudKit:

- record type `CD_<Model>`, with `CD_entityName`;
- a field `CD_<property>` for each property;
- String properties also get `CD_<property>_ckAsset`, used for values too big for a record;
- String and UUID → `STRING`, Date → `TIMESTAMP`, Double → `DOUBLE`, Int → `INT64`, Data → `BYTES`
  (also with a `_ckAsset` for large values).

Keep it in step with `Deets/Model/Models.swift` and `Deets/Model/PlanRecord.swift`. Production only accepts additions: a field can
never be removed or change type once deployed, so add a new property rather than change an old one.
