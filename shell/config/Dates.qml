pragma Singleton

import QtQuick
import Quickshell
import "dates.mjs" as D

Singleton {
    id: root
    readonly property var locale: Qt.locale()
    readonly property var words: ({ today: Tr.t("Today"), yesterday: Tr.t("Yesterday"), tomorrow: Tr.t("Tomorrow") })
    readonly property var f: D.formatter(locale, Settings.clock24, (d, p) => d.toLocaleString(locale, p),
                                         { long: Locale.LongFormat, short: Locale.ShortFormat, narrow: Locale.NarrowFormat }, words)
    readonly property int firstDay: f.firstDay

    function clock(d, seconds) { return f.clock(d, !!seconds); }
    function time(d) { return f.time(d); }
    function longDate(d) { return f.long(d); }
    function shortDate(d) { return f.short(d); }
    function dayMonth(d) { return f.dayMonth(d); }
    function dayMonthYear(d) { return f.dayMonthYear(d); }
    function monthYear(d) { return f.monthYear(d); }
    function monthYearParts(d) { return f.monthYearParts(d); }
    function weekday(d, full) { return f.weekday(d, !!full); }
    function weekdayTime(d) { return f.weekdayTime(d); }
    function day(d, now) { return f.day(d, now || new Date()); }
    function stamp(d, now) { return f.stamp(d, now || new Date()); }
    function weekdayNames(narrow) { return f.weekdayNames(!!narrow); }
    function lead(firstOfMonth) { return f.lead(firstOfMonth); }
    function weekOrder() { return D.weekOrder(firstDay); }
    function isWeekend(day) { return (locale.weekDays || [1, 2, 3, 4, 5]).indexOf(day) < 0; }
    function relativeDay(d, now) { return D.relativeDay(d, now || new Date(), words); }
    function dayOffset(d, now) { return D.dayOffset(d, now || new Date()); }
}
