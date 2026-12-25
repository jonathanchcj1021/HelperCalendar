package com.helpercalendar.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WeekOrderingTest {
    @Test
    fun mealsFollowSortOrderInsteadOfSlot() {
        val meals = listOf(
            sampleMeal(id = "breakfast", slot = "breakfast", sortOrder = 1),
            sampleMeal(id = "dinner", slot = "dinner", sortOrder = 0),
        )
        assertEquals(listOf("dinner", "breakfast"), meals.sortedForDay().map { it.id })
    }

    @Test
    fun movingTaskReordersIds() {
        assertEquals(listOf("b", "a"), movedIds(listOf("a", "b"), moving = "b", onto = "a"))
    }

    @Test
    fun oneSourceDayCopiesOntoEveryTargetDay() {
        assertEquals(
            listOf(
                CopyMealPair("2026-12-21", "2026-12-23"),
                CopyMealPair("2026-12-21", "2026-12-24"),
            ),
            pairCopyDates(listOf("2026-12-21"), listOf("2026-12-23", "2026-12-24")),
        )
    }

    @Test
    fun copyPairingRejectsOverlappingOrMismatchedDates() {
        assertEquals(null, pairCopyDates(listOf("2026-12-21"), listOf("2026-12-21")))
        assertEquals(null, pairCopyDates(listOf("2026-12-21", "2026-12-22"), listOf("2026-12-24")))
    }

    @Test
    fun mealDragPastHalfMeasuredRowMovesToNextItem() {
        assertEquals(1, reorderDropIndex(from = 0, dragOffsetPx = 90f, itemHeightPx = 160f, itemCount = 2))
    }

    @Test
    fun shortMealDragKeepsCurrentIndex() {
        assertEquals(0, reorderDropIndex(from = 0, dragOffsetPx = 40f, itemHeightPx = 160f, itemCount = 2))
    }

    @Test
    fun mealDragUsesMeasuredHeightInsteadOfFixedTaskHeight() {
        assertEquals(0, reorderDropIndex(from = 0, dragOffsetPx = 70f, itemHeightPx = 160f, itemCount = 2))
        assertEquals(1, reorderDropIndex(from = 0, dragOffsetPx = 70f, itemHeightPx = 72f, itemCount = 2))
    }

    @Test
    fun mealDragUsesNeighborHeights() {
        assertEquals(0, reorderDropIndex(from = 0, dragOffsetPx = 40f, heightsPx = listOf(140f, 140f), spacingPx = 10f))
        assertEquals(1, reorderDropIndex(from = 0, dragOffsetPx = 80f, heightsPx = listOf(140f, 140f), spacingPx = 10f))
        assertEquals(0, reorderDropIndex(from = 0, dragOffsetPx = 90f, heightsPx = listOf(140f, 200f), spacingPx = 10f))
        assertEquals(1, reorderDropIndex(from = 0, dragOffsetPx = 110f, heightsPx = listOf(140f, 200f), spacingPx = 10f))
        assertEquals(0, reorderDropIndex(from = 1, dragOffsetPx = -80f, heightsPx = listOf(140f, 140f), spacingPx = 10f))
    }

    @Test
    fun pendingMealOrderSurvivesReload() {
        val loaded = listOf(
            sampleMeal(id = "breakfast", slot = "breakfast", sortOrder = 1),
            sampleMeal(id = "dinner", slot = "dinner", sortOrder = 0),
        )
        val pending = mapOf("2026-12-21" to listOf("breakfast", "dinner"))
        assertEquals(listOf("breakfast", "dinner"), loaded.overlayPendingMealOrder(pending).sortedForDay().map { it.id })
    }

    @Test
    fun optimisticToggleFlipsCompletedImmediately() {
        val tasks = listOf(sampleTask(completed = false))
        val updated = tasks.withCompleted(id = "task-1", date = "2026-12-21", completed = true)
        assertTrue(updated.first().completed)
        val reverted = updated.withCompleted(id = "task-1", date = "2026-12-21", completed = false)
        assertFalse(reverted.first().completed)
    }

    @Test
    fun pendingCompletionSurvivesReload() {
        val loaded = listOf(sampleTask(completed = false))
        val pending = mapOf(taskCompletionKey("task-1", "2026-12-21") to true)
        assertTrue(loaded.overlayPending(pending).first().completed)
    }

    private fun sampleTask(completed: Boolean) = WeekTask(
        id = "task-1",
        date = "2026-12-21",
        originalText = "Sweep",
        completed = completed,
        sortOrder = 0,
    )

    private fun sampleMeal(id: String, slot: String, sortOrder: Int) = WeekMeal(
        id = id,
        date = "2026-12-21",
        slotWire = slot,
        dishOriginal = id,
        sortOrder = sortOrder,
    )
}
