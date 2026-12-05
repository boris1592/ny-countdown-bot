module chat_store;
import std;

const FILE_NAME @private = "chats.json";

struct Chat @private
{
	long chat_id;
	long message_id;
}

alias ChatsList @private = List{Chat};

struct Store
{
	ChatsList list;
	bool need_save;
}

fn void Store.init(&self) => self.list.init(mem);

fn void Store.dealloc(&self) => self.list.free();

fn sz Store.index_of(&self, long chat_id)
{
	foreach (i, chat : self.list)
	{
		if (chat.chat_id == chat_id) return i;
	}
	return -1;
}

fn void Store.add_chat(&self, long chat_id, long message_id)
{
	self.need_save = true;
	sz index = self.index_of(chat_id);
	if (index >= 0)
	{
		self.list[index].message_id = message_id;
		return;
	}

	self.list.push({ .chat_id = chat_id, .message_id = message_id });
}

fn void Store.remove_chat(&self, long chat_id)
{
	sz index = self.index_of(chat_id);
	if (index < 0) return;
	self.list.remove_unordered_at(index);
	self.need_save = true;
}

fn void? Store.load(&self) => @pool()
{
	File? file = file::open(FILE_NAME, "r");
	if (catch err = file)
	{
		if (err == io::FILE_NOT_FOUND) return;
		return err~;
	}
	defer file.close();

	Chat[]? chats = json::unmarshal(tmem, &file, Chat[]);
	if (catch err = chats)
	{
		log::error("Failed to parse %s: %s", FILE_NAME, err);
		return;
	}
	self.list.push_all(chats);
}

fn void? Store.save(&self) => @pool()
{
	if (!self.need_save) return;

	File file = file::open(FILE_NAME, "w")!;
	defer file.close();

	json::marshal_to(&file, self.list.array_view())!;
}
