import Raft

Kv := {
	storage : Dict(Str, Str),
}.{

	Command : [Get(Str), Put({ key : Str, value : Str }), Delete(Str)]

	server_run : { address_listen_str : Str, address_join_str : Str, node_id_str : Str } -> Try({}, _)
	server_run = |{ address_listen_str, address_join_str, node_id_str }| {
		url_listen = address_listen_str.split_last(":")?
		url_join = address_join_str.split_last(":")?
		node_id = U64.from_str(node_id_str)?
		config = { url_listen, url_join, node_id }

		Raft.run!(config, effects, storage)
		Ok({})
	}

	## Decode the log into the KV storage
	apply : Raft.Log -> {}
	apply = |log| {}

	get : Kv, Str -> Try(Str, [KeyNotFound])
	get = |kv, key| {
		kv.storage.get(key)
	}
	put : Kv, { key : Str, value : Str } -> Kv
	put = |kv, { key, value }| {
		{ ..kv, storage: kv.storage.insert(key, value) }
	}
	delete : Kv, Str -> Kv
	delete = |kv, key| {
		{ ..kv, storage: kv.storage.remove(key) }
	}
}
