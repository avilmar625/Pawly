package com.pawly.app.care.domain

import com.pawly.app.care.model.CareTask
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SharedCareScheduleTest {
    @Test fun crossPlatformLocalDates() {
        val lines = requireNotNull(javaClass.getResource("/pawly-care-schedule.tsv")).readText().lines()
            .drop(1).filter { it.isNotBlank() }
        assertTrue(lines.isNotEmpty())
        for (line in lines) {
            val (frequency, days, day, zone, expected) = line.split('\t')
            val date = LocalDate.parse(day).atTime(12, 0).atZone(ZoneId.of(zone)).toLocalDate()
            val task = CareTask(id = "fixture", title = "", responsible = "", frequency = frequency,
                completed = false, daysOfWeek = days.split(',').mapNotNull { it.toIntOrNull() })
            assertEquals(line, expected.toBooleanStrict(), CareTaskSchedule.isDueOn(task, date))
        }
    }
}
