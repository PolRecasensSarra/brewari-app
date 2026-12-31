package com.polrecasens.brewari.widget

import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** The dates of a bag. The app works them out; here they are only compared with today. */
data class BagDates(
    val roast: LocalDate,
    val ready: LocalDate,
    val useSoon: LocalDate,
    val best: LocalDate,
    /** What its age counts from: later than [roast] when it has been in the freezer. */
    val aged: LocalDate = roast,
)

enum class Stage(val color: Int) {
  RESTING(0xFF7A8A99.toInt()),
  PEAK(0xFF4E9A51.toInt()),
  USE_SOON(0xFFE0A030.toInt()),
  PAST(0xFFC0503A.toInt()),
}

/** The colour of a bag without a roast date. */
const val NO_DATE_COLOR = 0xFF84746A.toInt()

/** The dot of a bag in the freezer. */
const val FROZEN_COLOR = 0xFF4A9CC9.toInt()

/** A part of the bar, as long as its [days]. */
data class Segment(val stage: Stage, val days: Int)

/**
 * What the widgets say about a bag on the day [now], in the language of [words]. [frozen]: since
 * when it is in the freezer, where it does not age.
 */
class WidgetFreshness(
    private val dates: BagDates,
    now: LocalDate,
    private val words: WidgetWords,
    private val frozen: LocalDate? = null,
) {
  private val today = if (frozen != null && frozen < now) frozen else now

  val stage =
      when {
        today < dates.ready -> Stage.RESTING
        today < dates.useSoon -> Stage.PEAK
        today < dates.best -> Stage.USE_SOON
        else -> Stage.PAST
      }

  val label = if (frozen != null) words.frozen else words.stage(stage)

  /** Of the dot beside [label]. */
  val color = if (frozen != null) FROZEN_COLOR else stage.color

  private val toReady = days(today, dates.ready)
  private val toBest = days(today, dates.best)

  /** "Ready in 3 days", also for an unopened bag at home. */
  val ready = if (toReady == 1) words.readyTomorrow else words.readyIn(toReady)

  /** The line under the stage. */
  val detail =
      when {
        frozen != null -> words.since(words.date(frozen))
        stage == Stage.RESTING -> ready
        stage == Stage.PEAK -> words.daysLeft(toBest)
        stage == Stage.USE_SOON -> if (toBest == 1) words.lastDay else words.daysLeft(toBest)
        else -> words.since(words.date(dates.best))
      }

  val startLabel = words.roasted(words.date(dates.roast))

  /** Empty in the freezer: that day moves on. */
  val endLabel =
      when {
        frozen != null -> ""
        stage == Stage.PAST -> words.today
        else -> words.until(words.date(dates.best))
      }

  /** The same line as `Freshness.summary` in the app. */
  val summary: String
    get() {
      if (frozen != null) return label
      val more =
          when (stage) {
            Stage.RESTING ->
                if (toReady == 1) words.butReadyTomorrow else words.butReadyIn(toReady)
            Stage.USE_SOON -> if (toBest == 1) words.butLastDay else words.butDaysLeft(toBest)
            Stage.PEAK,
            Stage.PAST -> words.dayNumber(days(dates.aged, today))
          }
      return "$label · $more"
    }

  /** The parts of the bar that last at least a day. */
  val segments: List<Segment>

  /** Where today is on the bar, from 0 to 1. */
  val marker: Float

  init {
    val rest = days(dates.aged, dates.ready)
    val peak = days(dates.ready, dates.useSoon)
    val soon = days(dates.useSoon, dates.best)
    val total = rest + peak + soon
    // At least a day, as the best-until day is already past; at most as long as
    // the rest, so an old bag does not squash it.
    val past = if (stage == Stage.PAST) (-toBest).coerceIn(1, maxOf(1, total)) else 0
    segments =
        listOf(
                Segment(Stage.RESTING, rest),
                Segment(Stage.PEAK, peak),
                Segment(Stage.USE_SOON, soon),
                Segment(Stage.PAST, past),
            )
            .filter { it.days > 0 }
    marker =
        if (past > 0) 1f else (days(dates.aged, today).toFloat() / total).coerceIn(0f, 1f)
  }

  private companion object {
    fun days(from: LocalDate, to: LocalDate) = ChronoUnit.DAYS.between(from, to).toInt()
  }
}
