package com.helpercalendar.app

import kotlin.math.roundToInt

fun taskCompletionKey(id: String, date: String): String = "$id|$date"

fun reorderDropIndex(from: Int, dragOffsetPx: Float, itemHeightPx: Float, itemCount: Int): Int {
    if (itemCount <= 0) return 0
    if (itemHeightPx <= 0f) return from.coerceIn(0, itemCount - 1)
    val delta = (dragOffsetPx / itemHeightPx).roundToInt()
    return (from + delta).coerceIn(0, itemCount - 1)
}

fun reorderDropIndex(from: Int, dragOffsetPx: Float, heightsPx: List<Float>, spacingPx: Float): Int {
    if (heightsPx.isEmpty()) return 0
    val start = from.coerceIn(0, heightsPx.lastIndex)
    var target = start
    if (dragOffsetPx > 0f) {
        var traveled = 0f
        var index = start
        while (index < heightsPx.lastIndex) {
            val step = heightsPx[index + 1] + spacingPx
            if (dragOffsetPx > traveled + step / 2f) {
                target = index + 1
                traveled += step
                index += 1
            } else {
                break
            }
        }
    } else if (dragOffsetPx < 0f) {
        var traveled = 0f
        var index = start
        while (index > 0) {
            val step = heightsPx[index - 1] + spacingPx
            if (-dragOffsetPx > traveled + step / 2f) {
                target = index - 1
                traveled += step
                index -= 1
            } else {
                break
            }
        }
    }
    return target
}

fun movedIds(ids: List<String>, moving: String, onto: String): List<String>? {
    if (moving == onto) return null
    val from = ids.indexOf(moving)
    val to = ids.indexOf(onto)
    if (from < 0 || to < 0) return null
    val next = ids.toMutableList()
    val item = next.removeAt(from)
    next.add(to, item)
    return next
}

@JvmName("sortedTasksForDay")
fun List<WeekTask>.sortedForDay(): List<WeekTask> =
    sortedWith(compareBy<WeekTask> { it.sortOrder }.thenBy { it.id })

@JvmName("sortedMealsForDay")
fun List<WeekMeal>.sortedForDay(): List<WeekMeal> =
    sortedWith(
        compareBy<WeekMeal> { it.sortOrder }
            .thenBy { slotOrder(it.slot) }
            .thenBy { it.id },
    )

fun List<WeekTask>.withCompleted(id: String, date: String, completed: Boolean): List<WeekTask> =
    map { task ->
        if (task.id == id && task.date == date) task.copy(completed = completed) else task
    }

fun List<WeekTask>.overlayPending(pending: Map<String, Boolean>): List<WeekTask> =
    map { task ->
        val next = pending[taskCompletionKey(task.id, task.date)] ?: return@map task
        task.copy(completed = next)
    }

@JvmName("tasksWithDayOrder")
fun List<WeekTask>.withDayOrder(date: String, ids: List<String>): List<WeekTask> {
    val lookup = filter { it.date == date }.associateBy { it.id }
    val reordered = ids.mapIndexedNotNull { index, id -> lookup[id]?.copy(sortOrder = index) }
    return filter { it.date != date } + reordered
}

@JvmName("mealsWithDayOrder")
fun List<WeekMeal>.withDayOrder(date: String, ids: List<String>): List<WeekMeal> {
    val lookup = filter { it.date == date }.associateBy { it.id }
    val reordered = ids.mapIndexedNotNull { index, id -> lookup[id]?.copy(sortOrder = index) }
    return filter { it.date != date } + reordered
}

fun List<WeekMeal>.overlayPendingMealOrder(pending: Map<String, List<String>>): List<WeekMeal> {
    if (pending.isEmpty()) return this
    var next = this
    pending.forEach { (date, ids) ->
        next = next.withDayOrder(date, ids)
    }
    return next
}

private fun slotOrder(slot: MealSlot): Int = when (slot) {
    MealSlot.BREAKFAST -> 0
    MealSlot.LUNCH -> 1
    MealSlot.DINNER -> 2
}
