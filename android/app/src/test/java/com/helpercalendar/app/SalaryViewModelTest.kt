package com.helpercalendar.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SalaryViewModelTest {
    @Test
    fun helperCannotManageSalary() {
        assertFalse(SalaryViewModel.canManageSalary(UserRole.HELPER))
        assertTrue(SalaryViewModel.canManageSalary(UserRole.EMPLOYER))
    }
}
