module ny_countdown_bot;
import bot_core;
import chat_store;
import curl_loop;
import telegram_bot;
import curl;
import std;

fn void main() => @assert_leak()
{
	CurlResult result = curl::global_init(CurlGlobal.ALL);
	if (result != CurlResult.OK) abort(string::tformat("Cannot init curl: %s", result));
	defer curl::global_cleanup();

	String? token = env::tget_var("TOKEN");
	if (catch err = token) abort(string::tformat("Failed to read the TOKEN env variable: %s", err));

	Store store;
	store.init();
	defer store.dealloc();
	store.load()!!;

	State core_state;
	core_state.init(&store);

	curl_loop::EventLoop loop;
	loop.init();
	defer loop.dealloc();

	Bot{State} bot;
	bot.init(token, &loop, &core_state, &bot_core::handle_message);

	CurlMResult mresult = telegram_bot::run{State}(&bot);
	if (mresult != CurlMResult.OK)
	{
		log::error("Could not run the bot: %s", mresult);
		return;
	}

	CurlMResult res = curl_loop::@run(&loop)
	{
		bot_core::tick(&bot);

		if (catch err = store.save())
		{
			log::error("Could not save chat ids: %s", err);
			bot.stop();
		}
	};
	if (res != CurlMResult.OK) log::error("Got a non-OK code from run: %s", res);
}
