module bot_core;
import std;
import curl;
import chat_store;
import telegram_api;
import telegram_bot;

const GMT_OFFSET @private = 3 * 60 * 60;

struct State
{
	Store* store;
	Time last_update_time;
}

alias Bot @private = telegram_bot::Bot{State};

fn void State.init(&self, Store* store)
{
	self.store = store;
	self.last_update_time = { };
}

fn void handle_message(Message message, Bot* bot)
{
	switch (message.text.trim())
	{
		case "/start_countdown": start_countdown(bot, message.chat.id);
		case "/stop_countdown": stop_countdown(bot, message.chat.id);
	}
}

fn void tick(Bot* bot) => @pool()
{
	Time now = time::now();
	if (bot.user_data.last_update_time.add_minutes(1) >= now) return;
	bot.user_data.last_update_time = now;

	String message = format_message(now);

	foreach (chat : bot.user_data.store.list)
	{
		CurlMResult code = telegram_bot::edit_message{State}(
			bot,
			chat.chat_id,
			chat.message_id,
			message,
			null,
		);
		if (code != CurlMResult.OK) log::error("Got a non-OK code when trying to update a message: %s", code);
	}
}

fn void start_countdown(Bot* bot, long chat_id) @private
{
	CurlMResult code = telegram_bot::send_message{State}(
		bot,
		chat_id,
		"Скоро тут появится обратный отсчёт.",
		&on_countdown_message_sent,
	);
	if (code != CurlMResult.OK) log::error("Failed to send a message: %s", code);
}

fn void stop_countdown(Bot* bot, long chat_id) @private
{
	CurlMResult code = telegram_bot::send_message{State}(
		bot,
		chat_id,
		"Обратный отсчёт остановлен.",
		null,
	);
	if (code != CurlMResult.OK) log::error("Failed to send a message: %s", code);
	bot.user_data.store.remove_chat(chat_id);
}

fn void on_countdown_message_sent(
	Message message,
	Bot* bot,
) @private => bot.user_data.store.add_chat(message.chat.id, message.message_id);

fn String format_message(Time now) @private
{
	TzDateTime target = datetime::at_tz(
		year: datetime::from_time_tz(now, GMT_OFFSET).year + 1,
		gmt_offset: GMT_OFFSET,
	);
	Duration duration = target.time - now;

	List{String} parts;
	parts.tinit();

	add_part(&parts, &duration, time::DAY, "день", "дня", "дней");
	add_part(&parts, &duration, time::HOUR, "час", "часа", "часов");
	add_part(&parts, &duration, time::MIN, "минута", "минуты", "минут");

	if (parts.is_empty()) return "С новым годом!";

	DString out;
	out.tinit();
	out.append_string("До нового года ");

	foreach (i, part : parts)
	{
		switch
		{
			case i > 0 && i == parts.len() - 1: out.append_string(" и ");
			case i > 0: out.append_string(", ");
		}

		out.append_string(part);
	}

	out.append_string(".");
	return out.str_view();
}

fn void add_part(
	List{String}* out,
	Duration* duration,
	Duration unit,
	String single,
	String sub5,
	String over5
) @private
{
	long count = (long)(*duration / unit);
	if (count == 0) return;
	*duration -= count * unit;
	out.push(string::tformat("%d %s", count, genitive(count, single, sub5, over5)));
}

fn String genitive(long number, String single, String sub5, String over5) @private
{
	long mod100 = number % 100;
	long mod10  = number % 10;
	switch
	{
		case mod100 >= 10 && mod100 <= 20: return over5;
		case mod10 == 1: return single;
		case mod10 > 1 && mod10 < 5: return sub5;
		default: return over5;
	}
}
