module telegram_bot <UserData>;
import telegram_api;
import curl_loop;
import std;
import curl;

alias MessageHandleFn = fn void(Message msg, Bot* bot);

struct Bot
{
	String token;
	EventLoop* loop;
	long largest_update_id;
	bool did_stop;

	UserData* user_data;
	MessageHandleFn handler;
}

fn void Bot.init(&self, String token, EventLoop* loop, UserData* user_data, MessageHandleFn handler)
{
	self.token = token;
	self.loop = loop;
	self.largest_update_id = 0;
	self.did_stop = false;

	self.user_data = user_data;
	self.handler = handler;
}

fn void Bot.stop(&self) => self.did_stop = true;

fn CurlMResult run(Bot* bot)
{
	return curl_loop::@do_request(bot.loop, &on_update, bot ; Curl* handle)
	{
		telegram_api::get_updates(handle, bot.token, 0);
	};
}

struct MessageCallback @private
{
	Bot* bot;
	MessageHandleFn handler;
}

fn CurlMResult send_message(Bot* bot, long chat_id, String message, MessageHandleFn on_sent)
{
	MessageCallback* callback = alloc::new(mem, MessageCallback, { .bot = bot, .handler = on_sent });
	CurlMResult code = curl_loop::@do_request(bot.loop, &on_message_response, callback ; Curl* handle)
	{
		telegram_api::send_message(handle, bot.token, chat_id, message);
	};
	if (code != CurlMResult.OK) alloc::free(mem, callback);
	return code;
}

fn CurlMResult edit_message(Bot* bot, long chat_id, long message_id, String message, MessageHandleFn on_edited)
{
	MessageCallback* callback = alloc::new(mem, MessageCallback, { .bot = bot, .handler = on_edited });
	CurlMResult code = curl_loop::@do_request(bot.loop, &on_message_response, callback ; Curl* handle)
	{
		telegram_api::edit_message(handle, bot.token, chat_id, message_id, message);
	};
	if (code != CurlMResult.OK) alloc::free(mem, callback);
	return code;
}

fn void on_update(Curl* handle, CurlResult code, String response, void* user_data) @private
{
	Bot* bot = user_data;
	if (code != CurlResult.OK)
	{
		log::error("Got a non-OK code from curl after trying to get updates: %s", code);
		bot.stop();
		return;
	}

	CLong response_code;
	code = curl::easy_getinfo(handle, CurlInfoType.RESPONSE_CODE, &response_code);
	if (code != CurlResult.OK)
	{
		log::error("Got a non-OK code from curl after trying to updates status code: %s", code);
		bot.stop();
		return;
	}

	if (response_code != 200)
	{
		log::error("Telegram returned non-200 response code on update: %d", response_code);
		bot.stop();
		return;
	}

	if (catch err = handle_updates(bot, response)) log::error("Got an error while trying to handle updates: %s", err);

	if (bot.did_stop) return;

	CurlMResult res = curl_loop::@do_request(bot.loop, &on_update, bot ; Curl* new_handle)
	{
		telegram_api::get_updates(new_handle, bot.token, bot.largest_update_id + 1);
	};
	if (res != CurlMResult.OK) log::error("Got a non-OK code from curl while trying to get updates: %s", res);
}

fn void on_message_response(Curl* handle, CurlResult code, String response, void* user_data) @private
{
	MessageCallback* callback = user_data;
	defer alloc::free(mem, callback);

	if (code != CurlResult.OK)
	{
		log::error("Got a non-OK code from curl after a message action: %s", code);
		return;
	}

	CLong response_code;
	code = curl::easy_getinfo(handle, CurlInfoType.RESPONSE_CODE, &response_code);
	if (code != CurlResult.OK)
	{
		log::error("Got a non-OK code from curl after trying to get message action status code: %s", code);
		return;
	}

	if (response_code != 200)
	{
		log::error("Telegram returned non-200 response code on message action: %d", response_code);
		return;
	}

	@pool()
	{
		Message? msg = telegram_api::unmarshal_response(response, Message);
		if (catch err = msg)
		{
			log::error("Got an error unmarshalling message: %s", err);
			return;
		}

		if (!callback.handler) return;
		callback.handler(msg, callback.bot);
	};
}

fn void? handle_updates(Bot* bot, String body) @private => @pool()
{
	Update[] resp = telegram_api::unmarshal_response(body, Update[])!;
	foreach (update : resp)
	{
		bot.largest_update_id = max(bot.largest_update_id, update.update_id);
		bot.handler(update.message, bot);
	}
}
