'use strict';

(() => {
  function calendarDate(year, month, day) {
    const value = new Date(Date.UTC(year, month - 1, day));
    if (value.getUTCFullYear() !== year || value.getUTCMonth() + 1 !== month || value.getUTCDate() !== day) {
      return null;
    }
    return value.toISOString().slice(0, 10);
  }

  function parseDate(text) {
    if (/^\d{8}$/.test(text)) {
      return [calendarDate(+text.slice(0, 4), +text.slice(4, 6), +text.slice(6, 8))].filter(Boolean);
    }
    const [first, second, third] = text.split(/[-_.]/);
    if (first.length === 4) return [calendarDate(+first, +second, +third)].filter(Boolean);
    // Month-first and day-first poster collections can coexist in one folder.
    const possibilities = [calendarDate(+third, +first, +second), calendarDate(+third, +second, +first)];
    return [...new Set(possibilities.filter(Boolean))];
  }

  function match(filename, shows) {
    const name = String(filename || '').split(/[\\/]/).pop();
    const pattern = /(?:^|[^\d])(\d{4}([-_.])\d{1,2}\2\d{1,2}|\d{1,2}([-_.])\d{1,2}\3\d{4}|\d{8})(?!\d)/g;
    const dates = new Set();
    let count = 0, invalid = false, ambiguous = false, shortRange = false;
    let token;
    while ((token = pattern.exec(name))) {
      count++;
      const parsed = parseDate(token[1]);
      parsed.forEach(date => dates.add(date));
      if (!parsed.length) invalid = true;
      if (parsed.length > 1) ambiguous = true;
      // Multi-night prints sometimes omit the month and year after the first date.
      if (/^\s*(?:[-–—~&]|to\b|through\b|and\b)\s*\d{1,2}(?!\d)/i.test(name.slice(pattern.lastIndex))) {
        shortRange = true;
      }
    }

    const showIds = [...new Set(shows.filter(show => dates.has(show.date)).map(show => show.id))];
    let reason = 'exact';
    if (!count) reason = 'no-date';
    else if (count > 1 || shortRange) reason = 'multiple-dates';
    else if (invalid) reason = 'invalid-date';
    else if (ambiguous) reason = 'ambiguous-date';
    else if (!showIds.length) reason = 'no-show';
    else if (showIds.length > 1) reason = 'multiple-shows';
    return {showIds, reason};
  }

  if (typeof window !== 'undefined') window.itoolPosterMatch = match;
  if (typeof module !== 'undefined' && module.exports) module.exports = match;
})();
