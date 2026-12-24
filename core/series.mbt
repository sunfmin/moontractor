///|
/// How many of a series' newest values are compared, by their median, with
/// the best median of `BEST_OF` in a row before them (docs/adr/0087).
const NEWEST : Int32 = 10

///|
const BEST_OF : Int32 = 20

///|
/// How many times worse than that best the newest are once it got worse,
/// and under how many it has recovered.
const WORSE_BY : Double = 1.75

///|
const RECOVERED_UNDER : Double = 1.375

///|
/// A series got worse and has not recovered: the median of its newest
/// values against the best before them, each with the values, first and
/// last by index, it is the median of.
pub(all) struct Worse {
  now : Double
  now_of : (Int32, Int32)
  best : Double
  best_of : (Int32, Int32)
}

///|
/// The median of `values`, the lower of the middle two.
fn median(values : ArrayView[Double]) -> Double {
  let sorted = values.to_owned()
  sorted.sort()
  sorted[(sorted.length() - 1) / 2]
}

///|
/// Whether a quantity, better when lower or else when higher, got worse and
/// has not recovered, from every value of it, the oldest first. Judged from
/// the values alone, so the same series always says the same.
pub fn worsened(values : Array[Double], lower~ : Bool) -> Worse? {
  let past = (now : Double, best : Double, by : Double) => {
    best > 0.0 && (if lower { now >= best * by } else { now * by <= best })
  }
  let mut best : (Double, Int32)? = None
  let mut open = None
  for i in (NEWEST - 1)..<values.length() {
    let last = i - NEWEST
    if last >= BEST_OF - 1 {
      let m = median(values[last - BEST_OF + 1:last + 1])
      if best is None ||
        (best is Some((b, _)) && (if lower { m < b } else { m > b })) {
        best = Some((m, last))
      }
    }
    let now = median(values[i - NEWEST + 1:i + 1])
    open = match (open, best) {
      (Some((b, _)), _) if past(now, b, RECOVERED_UNDER) => open
      (Some(_), _) => None
      (None, Some((b, _))) if past(now, b, WORSE_BY) => best
      _ => None
    }
  }
  guard open is Some((b, end)) else { return None }
  let n = values.length()
  Some({
    now: median(values[n - NEWEST:]),
    now_of: (n - NEWEST, n - 1),
    best: b,
    best_of: (end - BEST_OF + 1, end),
  })
}
