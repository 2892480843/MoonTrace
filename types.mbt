///|
/// Times in the report are microseconds relative to the first interval.
/// The default projection includes only n2.task if any exist.
pub struct Summary {
  mode : String
  wall_us : Double
  work_us : Double
  busy_us : Double
  idle_us : Double
  peak : Int
  average : Double
  tasks : Int
  threads : Int
  intervals : Int
  records : Int
  ignored : Int
  problems : Int
} derive(ToJson)

///|
pub extend Summary with ToJson::{to_json}

///|
pub struct Task {
  id : Int
  name : String
  label : String
  kind : String
  category : String
  thread : Int
  depth : Int
  start_us : Double
  duration_us : Double
  self_us : Double
} derive(ToJson)

///|
pub extend Task with ToJson::{to_json}

///|
pub struct Thread {
  pid : String
  tid : String
  name : String
  rows : Int
  busy_us : Double
} derive(ToJson)

///|
pub extend Thread with ToJson::{to_json}

///|
/// Concurrent thread count on [start_us, next.start_us).
pub struct Level {
  start_us : Double
  active : Int
} derive(ToJson)

///|
pub extend Level with ToJson::{to_json}

///|
pub struct Hotspot {
  name : String
  kind : String
  count : Int
  total_us : Double
  self_us : Double
  max_us : Double
  worst_id : Int
} derive(ToJson)

///|
pub extend Hotspot with ToJson::{to_json}

///|
/// Safe projection without cmdline, source locations or raw argument maps.
/// Names are user-supplied and may themselves include sensitive information.
pub struct Report {
  summary : Summary
  tasks : Array[Task]
  threads : Array[Thread]
  activity : Array[Level]
  concurrency_us : Array[Double]
  hotspots : Array[Hotspot]
  graph : @graph.Plan?
  warnings : Array[String]
} derive(ToJson)

///|
pub extend Report with ToJson::{to_json}
