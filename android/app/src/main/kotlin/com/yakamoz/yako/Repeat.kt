package com.yakamoz.yako

import java.util.Calendar

/**
 * Hatırlatmanın yinelenmesi. Yazılışı lib/tasks/repeat.dart ile aynıdır:
 * "D" her gün, "W:1,3" haftanın günleri (1 pazartesi), "M:15" ayın günü,
 * "H:120:9:22" 120 dakikada bir, saat 9 ile 22 arasında.
 */
class Repeat private constructor(private val kind: String, private val numbers: List<Int>) {

    /** [after] zamanındaki hatırlatmadan sonraki. */
    fun next(after: Long): Long {
        val time = Calendar.getInstance().apply { timeInMillis = after }
        when (kind) {
            "D" -> time.add(Calendar.DATE, 1)
            "W" -> do time.add(Calendar.DATE, 1) while (time.weekday !in numbers)
            "M" -> {
                time.toMonthDay()
                if (time.timeInMillis <= after) {
                    time.set(Calendar.DATE, 1)
                    time.add(Calendar.MONTH, 1)
                    time.toMonthDay()
                }
            }
            else -> {
                time.timeInMillis = after + numbers[0] * 60_000L
                if (!time.inHours) {
                    if (time.minutes > numbers[2] * 60) time.add(Calendar.DATE, 1)
                    time.set(Calendar.HOUR_OF_DAY, numbers[1])
                    time.set(Calendar.MINUTE, 0)
                    time.set(Calendar.SECOND, 0)
                    time.set(Calendar.MILLISECOND, 0)
                }
            }
        }
        return time.timeInMillis
    }

    /** İstenen ilk zaman; geçmişte kaldıysa veya güne uymuyorsa ilk uygun zaman. */
    fun first(at: Long, now: Long): Long {
        var time = if (fits(at)) at else next(at)
        while (time <= now) time = next(time)
        return time
    }

    /** Zamanı gelmiş son yineleme; telefon kapalıyken kaçanlar tek tek çalmaz. */
    fun latest(at: Long, now: Long): Long {
        var time = at
        while (true) {
            val following = next(time)
            if (following > now) return time
            time = following
        }
    }

    private fun fits(at: Long): Boolean {
        val time = Calendar.getInstance().apply { timeInMillis = at }
        return when (kind) {
            "D" -> true
            "W" -> time.weekday in numbers
            "M" -> time.get(Calendar.DATE) == time.monthDay
            else -> time.inHours
        }
    }

    private val Calendar.weekday get() = (get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1

    /** Ayın 31'i, kısa aylarda son gündür. */
    private val Calendar.monthDay
        get() = minOf(numbers[0], getActualMaximum(Calendar.DATE))

    private fun Calendar.toMonthDay() = set(Calendar.DATE, monthDay)

    private val Calendar.minutes get() = get(Calendar.HOUR_OF_DAY) * 60 + get(Calendar.MINUTE)

    private val Calendar.inHours get() = minutes in numbers[1] * 60..numbers[2] * 60

    companion object {
        /** Yazılış Dart tarafında denetlenir; yine de bozuksa null. */
        fun parse(spec: String?): Repeat? {
            val parts = spec?.split(":", ",") ?: return null
            val numbers = parts.drop(1).map { it.toIntOrNull() ?: return null }
            val valid = when (parts[0]) {
                "D" -> numbers.isEmpty()
                "W" -> numbers.isNotEmpty() && numbers.all { it in 1..7 }
                "M" -> numbers.size == 1 && numbers[0] in 1..31
                "H" -> numbers.size == 3 && numbers[0] >= 15 &&
                    numbers[1] in 0..22 && numbers[2] in numbers[1] + 1..23
                else -> false
            }
            return if (valid) Repeat(parts[0], numbers) else null
        }
    }
}
