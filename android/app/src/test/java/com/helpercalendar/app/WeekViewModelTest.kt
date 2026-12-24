package com.helpercalendar.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WeekViewModelTest {
    @Test
    fun helperCannotEditPlan() {
        assertFalse(WeekViewModel.canEditPlan(UserRole.HELPER))
        assertTrue(WeekViewModel.canEditPlan(UserRole.EMPLOYER))
    }
}
