package com.yakamoz.yako

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import java.text.SimpleDateFormat
import java.util.TimeZone

class RepeatTest {
    private val format = SimpleDateFormat("yyyy-MM-dd HH:mm")

    @Before
    fun turkey() {
        TimeZone.setDefault(TimeZone.getTimeZone("Europe/Istanbul"))
        format.timeZone = TimeZone.getDefault()
    }

    private fun at(text: String) = format.parse(text)!!.time

    private fun chain(spec: String, start: String, count: Int): List<String> {
        val repeat = Repeat.parse(spec)!!
        return generateSequence(at(start)) { repeat.next(it) }
            .drop(1).take(count).map { format.format(it) }.toList()
    }

    @Test
    fun `her gun`() = assertEquals(
        listOf("2027-02-28 09:00", "2027-03-01 09:00"), chain("D", "2027-02-27 09:00", 2),
    )

    // 1 Ocak 2027 cuma.
    @Test
    fun `haftanin gunleri`() = assertEquals(
        listOf("2027-01-03 08:30", "2027-01-04 08:30", "2027-01-06 08:30", "2027-01-10 08:30"),
        chain("W:1,3,7", "2027-01-01 08:30", 4),
    )

    @Test
    fun `ayin 31i kisa ayda son gun, sonra yine 31`() = assertEquals(
        listOf("2027-02-28 10:00", "2027-03-31 10:00", "2027-04-30 10:00"),
        chain("M:31", "2027-01-31 10:00", 3),
    )

    @Test
    fun `saatlik, gece susar`() = assertEquals(
        listOf("2027-01-01 21:10", "2027-01-02 09:00", "2027-01-02 11:00"),
        chain("H:120:9:22", "2027-01-01 19:10", 3),
    )

    @Test
    fun `gece yarisini gecen aralik ayni sabaha gider`() = assertEquals(
        listOf("2027-01-02 09:00"), chain("H:240:9:22", "2027-01-01 21:00", 1),
    )

    @Test
    fun `ilk zaman gecmisse veya gune uymuyorsa ileri alinir`() {
        fun first(spec: String, at: String, now: String) =
            format.format(Repeat.parse(spec)!!.first(at(at), at(now)))
        assertEquals("2027-01-02 09:00", first("D", "2027-01-01 09:00", "2027-01-01 12:00"))
        assertEquals("2027-01-01 15:00", first("D", "2027-01-01 15:00", "2027-01-01 12:00"))
        assertEquals("2027-01-04 09:00", first("W:1", "2027-01-02 09:00", "2027-01-01 12:00"))
        assertEquals("2027-01-15 09:00", first("M:15", "2027-01-02 09:00", "2027-01-01 12:00"))
        assertEquals("2027-01-02 09:00", first("H:120:9:22", "2027-01-01 23:30", "2027-01-01 21:30"))
    }

    @Test
    fun `telefon kapaliyken kacanlardan yalnizca sonuncusu`() {
        val repeat = Repeat.parse("D")!!
        val last = repeat.latest(at("2027-01-01 09:00"), at("2027-01-05 08:00"))
        assertEquals("2027-01-04 09:00", format.format(last))
        assertEquals(at("2027-01-01 09:00"), repeat.latest(at("2027-01-01 09:00"), at("2027-01-01 09:05")))
    }

    @Test
    fun `bozuk yazilis`() {
        for (spec in listOf(null, "", "X", "W", "W:8", "M:0", "H:5:9:22", "H:60:22:9", "H:60", "D:1", "W:a")) {
            assertNull(spec, Repeat.parse(spec))
        }
    }
}
