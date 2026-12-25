package com.helpercalendar.app

data class CopyMealPair(
    val source: String,
    val target: String,
)

fun pairCopyDates(sourceDates: List<String>, targetDates: List<String>): List<CopyMealPair>? {
    val sources = sourceDates.distinct().sorted()
    val targets = targetDates.distinct().sorted()
    if (sources.isEmpty() || targets.isEmpty()) return null
    if (targets.any { it in sources }) return null
    if (sources.size == 1) {
        return targets.map { CopyMealPair(sources.first(), it) }
    }
    if (sources.size != targets.size) return null
    return sources.zip(targets) { source, target -> CopyMealPair(source, target) }
}
