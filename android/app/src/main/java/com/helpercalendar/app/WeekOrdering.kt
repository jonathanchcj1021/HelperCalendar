package com.helpercalendar.app

fun taskCompletionKey(id: String, date: String): String = "$id|$date"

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

private fun slotOrder(slot: MealSlot): Int = when (slot) {
    MealSlot.BREAKFAST -> 0
    MealSlot.LUNCH -> 1
    MealSlot.DINNER -> 2
}
