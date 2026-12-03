module telegram_api;
import curl;
import std;

excuse TELEGRAM_ERROR;

const BASE_URL @private = "https://api.telegram.org/bot";

struct Chat
{
	long id;
}

struct Message
{
	long message_id;
	Chat chat;
	String text;
}

struct Update
{
	long update_id;
	Message message;
}

struct Response<Result> @private
{
	bool ok;
	String description;
	Result result;
}

macro unmarshal_response(String response, $Type)
{
	Response{$Type} resp = json::unmarshal(tmem, response, Response{$Type})!;
	if (!resp.ok)
	{
		log::error("Telegram returned an error: %s", resp.description);
		return TELEGRAM_ERROR~;
	}

	return resp.result;
}

fn void get_updates(Curl* handle, String token, long offset) => @pool()
{
	String url = string::tformat(
		"%s%s/getUpdates?timeout=60&allowed_updates=message&offset=%d",
		BASE_URL,
		token,
		offset
	);
	curl::easy_setopt(handle, CurlOption.URL, url.zstr_tcopy());
	curl::easy_setopt(handle, CurlOption.SERVER_RESPONSE_TIMEOUT, 61);
	curl::easy_setopt(handle, CurlOption.HTTPGET);
}

fn void send_message(Curl* handle, String token, long chat_id, String text) => @pool()
{
	ZString escaped_message = curl::easy_escape(handle, text.ptr, text.len);
	defer curl::free(escaped_message);
	String url = string::tformat(
		"%s%s/sendMessage?chat_id=%d&text=%s",
		BASE_URL,
		token,
		chat_id,
		escaped_message,
	);
	curl::easy_setopt(handle, CurlOption.URL, url.zstr_tcopy());
	curl::easy_setopt(handle, CurlOption.HTTPGET);
}

fn void edit_message(Curl* handle, String token, long chat_id, long message_id, String text) => @pool()
{
	ZString escaped_message = curl::easy_escape(handle, text.ptr, text.len);
	defer curl::free(escaped_message);
	String url = string::tformat(
		"%s%s/editMessageText?chat_id=%d&message_id=%d&text=%s",
		BASE_URL,
		token,
		chat_id,
		message_id,
		escaped_message,
	);
	curl::easy_setopt(handle, CurlOption.URL, url.zstr_tcopy());
	curl::easy_setopt(handle, CurlOption.HTTPGET);
}
