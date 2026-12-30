# How Tuppence writes every date, such as "Wed 30 Dec 2026": date.to_fs(:day).
Date::DATE_FORMATS[:day] = Time::DATE_FORMATS[:day] = "%a %-d %b %Y"
