module curl_loop;
import std;
import curl;

alias RequestDoneFn = fn void(Curl* handle, CurlResult code, String response, void* custom);

struct PoolEntry @private
{
	Curl* handle;
	PoolEntry* next;
	DString response_buf;
	void* custom;
	RequestDoneFn callback;
}

const MAX_POOL_SIZE @private = 10;

struct EventLoop
{
	CurlM* handle;
	PoolEntry* pool;
	int pool_size;
	bool did_add_handles;
}

fn void EventLoop.init(&self)
{
	self.handle = curl::multi_init();
	self.pool = null;
	self.pool_size = 0;
	self.did_add_handles = false;
}

fn void EventLoop.dealloc(&self)
{
	PoolEntry* entry = self.pool;
	while (entry != null)
	{
		curl::easy_cleanup(entry.handle);
		entry.response_buf.free();

		PoolEntry* next = entry.next;
		alloc::free(mem, entry);
		entry = next;
	}

	CurlMResult res = curl::multi_cleanup(self.handle);
	if (res != CurlMResult.OK) log::error("Got a non-OK code from multi_cleanup: %s", res);
}

fn PoolEntry* acquire(EventLoop* loop) @private
{
	if (loop.pool != null)
	{
		PoolEntry* entry = loop.pool;
		loop.pool = entry.next;
		loop.pool_size--;
		return entry;
	}

	PoolEntry* entry = alloc::alloc(mem, PoolEntry);
	entry.handle = curl::easy_init();
	entry.next = null;
	entry.response_buf.init(mem);
	entry.callback = null;
	entry.custom = null;
	return entry;
}

fn void release(EventLoop* loop, PoolEntry* entry) @private
{
	if (loop.pool_size >= MAX_POOL_SIZE)
	{
		curl::easy_cleanup(entry.handle);
		entry.response_buf.free();
		alloc::free(mem, entry);
		return;
	}

	curl::easy_reset(entry.handle);
	entry.next = loop.pool;
	loop.pool = entry;
	loop.pool_size++;
	entry.response_buf.clear();
	entry.callback = null;
	entry.custom = null;
}

fn usz write_response(char* buffer, usz size, usz nitems, PoolEntry* entry) @private
{
	entry.response_buf.append_bytes(buffer[:nitems]);
	return nitems;
}

macro CurlMResult @do_request(EventLoop* loop, RequestDoneFn done, void* custom; @body(Curl* handle)) => @pool()
{
	PoolEntry* entry = acquire(loop);
	entry.callback = done;
	entry.custom = custom;

	@body(entry.handle);

	curl::easy_setopt(entry.handle, CurlOption.PRIVATE, entry);
	curl::easy_setopt(entry.handle, CurlOption.WRITEDATA, entry);
	curl::easy_setopt(entry.handle, CurlOption.WRITEFUNCTION, &write_response);

	CurlMResult res = curl::multi_add_handle(loop.handle, entry.handle);
	if (res == CurlMResult.OK)
	{
		loop.did_add_handles = true;
	}
	else
	{
		release(loop, entry);
	}

	return res;
}

macro CurlMResult @run(EventLoop* loop; @tick())
{
	CInt running;

	while (true)
	{
		CurlMResult res = curl::multi_perform(loop.handle, &running);
		if (res != CurlMResult.OK) return res;
		loop.did_add_handles = false;

		while (true)
		{
			CInt queue_len;
			CurlMsg* msg = curl::multi_info_read(loop.handle, &queue_len);

			if (!msg) break;
			if (msg.msg != CurlMsgType.DONE) continue;

			res = curl::multi_remove_handle(loop.handle, msg.easy_handle);
			if (res != CurlMResult.OK) log::error("Got a non-OK code from multi_remove_handle: %d", res);

			PoolEntry* entry;
			CurlResult get_res = curl::easy_getinfo(msg.easy_handle, CurlInfoType.PRIVATE, &entry);
			if (get_res != CurlResult.OK)
			{
				log::error("Got a non-OK code from easy_getinfo: %s", get_res);
				continue;
			}

			entry.callback(entry.handle, msg.data.result, entry.response_buf.str_view(), entry.custom);
			release(loop, entry);
		}

		@tick();

		if (loop.did_add_handles) continue;

		if (!running) break;

		res = curl::multi_poll(loop.handle, null, 0, 1000, null);
		if (res != CurlMResult.OK) return res;
	}

	return CurlMResult.OK;
}
