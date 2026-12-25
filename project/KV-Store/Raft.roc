import TestUtils

Raft := [].{

	log_entries_max : U64
	log_entries_max = 10_000

	append_batch_max : U64
	append_batch_max = 64

	apply_per_step_max : U64
	apply_per_step_max = 64

	pending_clients_max : U64
	pending_clients_max = 256

	Bytes : List(U8)
	NodeId := U64.{
		to_hash : _
		is_eq : _
		to_U64 = |NodeId.(a)| a
	}
	Term := U64.{
		is_eq : _
		is_lt = |Term.(a), Term.(b)| a < b
		is_lte = |Term.(a), Term.(b)| a <= b
		is_gt = |Term.(a), Term.(b)| a > b
		is_gte = |Term.(a), Term.(b)| a >= b
		to_u64 = |Term.(a)| a
		increment_by : Term, U64 -> Term
		increment_by = |Term.(a), increment| Term.(a + increment)
		order_relative_to : Term, Term -> [Before, Same, After]
		order_relative_to = |Term.(a), Term.(b)| a.order_relative_to(b)

		expect Term.(1).order_relative_to(Term.(2)) == Before
		expect Term.(1).order_relative_to(Term.(1)) == Same
		expect Term.(2).order_relative_to(Term.(1)) == After

	}

	## Represents the log index across notes, so LogIndex.(2) should be the third log on all nodes
	## which points to the actual log entry that the nodes thinks is the correct third one in the log
	LogIndex := U64.{
		to_hash : _
		is_eq : _
		is_lt = |LogIndex.(a), LogIndex.(b)| a < b
		is_lte = |LogIndex.(a), LogIndex.(b)| a <= b
		is_gt = |LogIndex.(a), LogIndex.(b)| a > b
		is_gte = |LogIndex.(a), LogIndex.(b)| a >= b

		to_U64 = |LogIndex.(a)| a

		advance_by : LogIndex, U64 -> LogIndex
		advance_by = |LogIndex.(a), offset| LogIndex.(a + offset)

		min : LogIndex, LogIndex -> LogIndex
		min = |LogIndex.(a), LogIndex.(b)| if (a > b) LogIndex.(b) else LogIndex.(a)
		max : LogIndex, LogIndex -> LogIndex
		max = |LogIndex.(a), LogIndex.(b)| if (a < b) LogIndex.(b) else LogIndex.(a)

	}

	## Node Config passed to run!
	Config : {
		id : NodeId,
		random_seed : U32,
		peers : List(NodeId),
		timeout_heartbeat_ms : U64,
		timeout_election_ms_min : U64,
		timeout_election_ms_max : U64,
	}

	## Incoming messages by other nodes
	Incoming(client_id) : [
		Peer({ from : NodeId, data : Bytes }),
		Client({ from : client_id, data : Bytes }),
		Timeout,
	]

	## Functions the lib user has to implement
	Effects(client_id, err) : {
		## Receive an incoming messeage from another node
		recv! : { timeout_ms : U64 } => Try(Incoming(client_id), err),

		## Send a messeage to another node, the messages data is provided by the raft library
		send_peer! : NodeId, Bytes => Try({}, err),

		## Send a message back to a client
		send_client! : client_id, ClientReply => Try({}, err),

		## Time.now() in ms
		now_ms! : () => U64,

		log! : Str => {},
	}

	ClientReply : [
		Applied(Bytes),
		NotLeader([Unknown, Leader(NodeId)]),
	]

	run! : Config, Effects(client_id, err), storage => Try({}, err) where [storage.apply : storage, Bytes -> (storage, Bytes)]
	run! = |
		config,
		{
			recv!,
			send_peer!,
			send_client!,
			now_ms!,
			log!,
		},
		storage,
	| {
		Ok({})
	}

	LeaderState : {
		index_next : Dict(NodeId, LogIndex),
		index_match : Dict(NodeId, LogPosition(LogIndex)),

	}

	Node := {
		# persistent state on all servers
		term : Term,
		voted_for : [NotVoted, Voted(NodeId)],
		log : Log,

		# volatile state on all servers
		committed_last : LogPosition(LogIndex), # highest log entry index known to be commited
		applied_last : LogPosition(LogIndex), # highest log entry applied to the state machine

		role : [Follower({ leader : [Unknown, Known(NodeId)] }), Candidate({ votes_received : Set(NodeId) }), Leader(LeaderState)],
		# volatile state on leaders (reinitialized after election)
		# this goes into the leader state but the List(LogIndex) is wrong
		# index_next ?: List(LogIndex), # index of the next log entry to send to each server (init at 0)
		# index_match ?: List(LogIndex), # index of the highest log entry know to be replicated on each server (init at 0)

	}.{
		is_eq : _

		new : () -> Node
		new = || {
			{
				term: Term.(0),
				committed_last: Start,
				applied_last: Start,
				log: Log.([]),
				role: Follower({ leader: Unknown }),
				voted_for: NotVoted,
			}
		}
	}

	## A list of log entries which is anchored in LogIndex.(0)
	## Every slice of log entries that does not start with LogIndex.(0) (meaning the actual first
	## log of the system) should be a List(LogEntry)
	Log := List(LogEntry).{

		is_eq : _

		get : Log, LogIndex -> Try(LogEntry, [OutOfBounds])
		get = |Log.(entries), index| {
			entries.get(index.to_U64())
		}

		len : Log -> U64
		len = |Log.(entries)| {
			entries.len()
		}

		last_position : Log -> LogPositionTerm
		last_position = |Log.(entries)| {
			match entries.last() {
				Ok(entry) => Entry({ term: entry.term, index: LogIndex.(entries.len() - 1) })
				Err(ListWasEmpty) => Start
			}
		}

		is_empty : Log -> Bool
		is_empty = |Log.(entries)| {
			entries.is_empty()
		}

		take_including : Log, LogPosition(LogIndex) -> Log
		take_including = |Log.(entries), position| {
			match position {
				Start => Log.([])
				Entry(index) => {
					assert(index.to_U64() < entries.len(), || "take_including: index is higher then the log len")
					Log.(entries.sublist({ start: 0, len: index.to_U64() + 1 }))
				}
			}
		}

		take_before : Log, LogIndex -> Log
		take_before = |Log.(entries), LogIndex.(index)| {
			assert(
				index <= entries.len(),
				|| "take_before: LogIndex(${Str.inspect(index)}) is out of bounds, Log.len(): ${Str.inspect(entries.len())}",
			)
			Log.(entries.take_first(index))
		}

		append_entries : Log, List(LogEntry) -> Log
		append_entries = |
			Log.(entries_a),
			entries_b,
		| {
			var $term
			match entries_a.last() {
				Ok(entry_a) => {
					$term = entry_a.term
				}
				Err(ListWasEmpty) => {
					$term = Term.(0)
				}
			}
			for entry in entries_b {
				assert(
					entry.term >= $term,
					|| "Terms of the entries to append are not monotomically increasing.",
				)
				$term = entry.term
			}
			Log.(entries_a.concat(entries_b))
		}

		entries_from : Log, LogIndex -> List(LogEntry)
		entries_from = |Log.(entries), LogIndex.(index)| {
			assert(index <= entries.len(), || "entries_from: index is higher then the log  len")
			entries.drop_first(index)
		}
		expect Log.([{ term: Term.(1), data: Command([1]) }, { term: Term.(2), data: Command([2]) }])
			.entries_from(LogIndex.(1)) == [{ term: Term.(2), data: Command([2]) }]
		expect Log.([{ term: Term.(1), data: Command([1]) }, { term: Term.(2), data: Command([2]) }])
			.entries_from(LogIndex.(0)) == [
			{ term: Term.(1), data: Command([1]) },
			{ term: Term.(2), data: Command([2]) },
		]

	}

	LogPosition(payload) := [Start, Entry(payload)].{
		is_eq : _
		is_at_most_as_high_as : LogPosition(LogIndex), LogPosition(LogIndex) -> Bool
		is_at_most_as_high_as = |a, b| match (a, b) {
			(Start, Start) => True
			(Start, Entry(_)) => True
			(Entry(_), Start) => False
			(Entry(index_a), Entry(index_b)) => if (index_a <= index_b) True else False
		}
		next_after : LogPosition -> LogIndex
		next_after = |current| match current {
			Start => LogIndex.(0)
			Entry(index) => index.advance_by(1)

		}

		min : LogPosition(LogIndex), LogPosition(LogIndex) -> LogPosition(LogIndex)
		min = |a, b| if (a.is_at_most_as_high_as(b)) a else b

		max : LogPosition(LogIndex), LogPosition(LogIndex) -> LogPosition(LogIndex)
		max = |a, b| if (a.is_at_most_as_high_as(b)) b else a
	}
	LogPositionTerm : LogPosition({ term : Term, index : LogIndex })
	# Command : [Get(Bytes), Put({ key : Bytes, value : Bytes }), Delete(Bytes)]

	EntryPayload : [NoOp, Command(Bytes)]
	LogEntry : {
		term : Term,
		data : EntryPayload,
	}

	AppendEntriesRequest : {
		term : Term,
		id : NodeId,
		log_previous_entry : LogPositionTerm,
		committed_last : LogPosition(LogIndex),
		log_entries : List(LogEntry),
	}

	AppendEntriesReply : {
		term : Term, # current term of the node for leader to update itself
		log_prev_matched : Bool, # true if follower contained entry matching prev_log_index and prev_log_term
		index_match : LogPosition(LogIndex),
	}

	Request : [AppendEntriesRequest(AppendEntriesRequest), VoteRequest(VoteRequest)]

	VoteRequest : {
		term_candidate : Term,
		id_candidate : NodeId,
		log_entry_last : LogPositionTerm,
	}

	VoteReply : {
		term : Term, # for candidate to update itself
		vote_granted : Bool,
	}

	Reply : [AppendEntriesReply(AppendEntriesReply), VoteReply(VoteReply)]

	PeerMessage : [Req(Request), Rep(Reply)]

	process_request : Node, Request -> { node_updated : Node, reply : Reply }
	process_request = |node, request| {
		result = match request {
			AppendEntriesRequest(req) => {
				node_stepped = step_down_if_higher_term(node, req.term)
				if req.term < node.term {
					{ node_updated: node_stepped, reply: AppendEntriesReply({ term: node.term, log_prev_matched: False, index_match: Start }) }
				} else {
					# check if and where we have to add entries
					node_updated = { ..node_stepped, role: Follower({ leader: Known(req.id) }) }
					match check_append_new_entries(node_updated.log, req.log_previous_entry) {
						# update/append entries
						Ok(leader_log_previous_entry) => {
							# get the whole new log
							node_log_new = add_entries({
								node_log: node_updated.log,
								leader_log_previous_entry,
								incoming: req.log_entries,
							})
							index_last_new_entry = get_last_new_entry_index(
								leader_log_previous_entry,
								req.log_entries.len(),
							)
							index_committed_new = advance_commit_index({
								node_committed_last: node_updated.committed_last,
								index_last_new_entry,
								leader_commit_index: req.committed_last,
							})
							# return new node and the reply
							{
								node_updated: {
									..node_updated,
									log: node_log_new,
									committed_last: index_committed_new,
								},
								reply: AppendEntriesReply({ term: node_updated.term, log_prev_matched: True, index_match: index_last_new_entry }),
							}
						}
						# don't append anything
						Err(PreviousEntryMismatch) => {
							node_updated,
							reply: AppendEntriesReply({ term: node_updated.term, log_prev_matched: False, index_match: Start }),
						}
					}
				}
			}
			VoteRequest(req) => {
				node_updated = step_down_if_higher_term(node, req.term_candidate)
				if req.term_candidate < node.term {
					{ node_updated, reply: VoteReply({ term: node.term, vote_granted: False }) }
				} else {
					can_vote = match node_updated.voted_for {
						NotVoted => True
						Voted(id) => id == req.id_candidate
					}

					vote_granted = if can_vote {
						candidate_log_is_at_least_up_to_date({
							last_log_entry_follower: node_updated.log.last_position(),
							last_log_entry_candidate: req.log_entry_last,
						})
					} else {
						False
					}

					if vote_granted {
						{
							node_updated: { ..node_updated, voted_for: Voted(req.id_candidate) },
							reply: VoteReply({ term: node_updated.term, vote_granted: True }),
						}
					} else {
						{
							node_updated,
							reply: VoteReply({ term: node_updated.term, vote_granted: False }),
						}
					}
				}
			}
		}
		assert_step({ node_old: node, node_new: result.node_updated })
		result
	}

	process_reply : Node, { self : NodeId, from : NodeId, reply : Reply, peers : List(NodeId) } -> Node
	process_reply = |node, { self, from, reply, peers }| {
		assert(peers.contains(from), || "Peers do not include the sender")
		reply_term = match reply {
			AppendEntriesReply(r) => r.term
			VoteReply(r) => r.term
		}
		node_updated = match reply_term.order_relative_to(node.term) {
			Before => node
			After => step_down_if_higher_term(node, reply_term)
			Same => {
				match (node.role, reply) {
					(Candidate({ votes_received }), VoteReply(vote_reply)) => {
						if vote_reply.vote_granted {
							current_votes = votes_received.insert(from)
							if current_votes.len() * 2 > peers.len() + 1 {
								become_leader(node, peers, self)
							} else {
								{ ..node, role: Candidate({ votes_received: current_votes }) }
							}
						} else {
							node
						}
					}
					(Leader(leader_state), AppendEntriesReply(ae_reply)) => {
						if ae_reply.log_prev_matched {
							{
								..node,
								role: Leader(
									{ index_match: leader_state.index_match.insert(from, ae_reply.index_match), index_next: leader_state.index_next }, # FIX
								),
							}
						} else {
							node
						}
					}
					_ => node
				}
			}
		}
		assert_step({ node_new: node_updated, node_old: node })
		node_updated
	}
}

assert_step : { node_old : Node, node_new : Node } -> {}
assert_step = |{ node_old, node_new }| {
	debug_str = || "\nnode_old: ${Str.inspect(node_old)}\nnode_new: ${Str.inspect(node_new)}\n"

	assert(
		node_old.committed_last.is_at_most_as_high_as(node_new.committed_last),
		|| "The old node has a higher commit index then the new one${debug_str()}",
	)

	last_log_entry = if node_new.log.is_empty() {
		Start
	} else {
		Entry(LogIndex.(node_new.log.len() - 1))
	}
	assert(
		node_new.committed_last.is_at_most_as_high_as(last_log_entry),
		|| "The committed index is higher then the log length${debug_str()}",
	)
	assert(
		node_new.applied_last.is_at_most_as_high_as(node_new.committed_last),
		|| \\ The last applied index: ${Str.inspect(node_new.applied_last)} is higher then the last
			\\ committed index: ${Str.inspect(node_new.committed_last)}
	)

	assert(node_old.term <= node_new.term, || "Old term is higher then then the new one${debug_str()}")

	logs_committed_old = node_old.log.take_including(node_old.committed_last)
	# we use the committed_index of the old node here since it cannot have the newly committed ones
	logs_committed_new = node_new.log.take_including(node_old.committed_last)
	assert(logs_committed_old == logs_committed_new, || "The committed logs changed${debug_str()}")
}

assert : Bool, (() -> Str) -> {}
assert = |ok, message| if (ok) {} else crash message()

step_down_if_higher_term : Node, Term -> Node
step_down_if_higher_term = |node, incoming_term| {
	if incoming_term > node.term {
		{ ..node, term: incoming_term, role: Follower({ leader: Unknown }), voted_for: NotVoted }
	} else {
		node
	}
}

become_leader : Node, List(NodeId), NodeId -> Node
become_leader = |node, peers, id_self| {
	match node.voted_for {
		NotVoted => assert(False, || "You should've voted for youself before you become leader")
		Voted(id) => assert(id == id_self, || "You cannot become leader if you voted for one of your peers")
	}
	assert(
		match node.role {
			Candidate(_) => True
			_ => False
		},
		|| "Node has to be a candidate to become a leader",
	)
	{
		..node,
		role: Leader({
			index_next: Dict.from_list(peers.map(|peer| (peer, LogIndex.(node.log.len())))),
			index_match: Dict.from_list(peers.map(|peer| (peer, Start))),
		}),
	}
}

start_election : Node, NodeId -> { node_updated : Node, request : VoteRequest }
start_election = |node, id_self| {
	assert(
		match node.role {
			Leader(_) => False
			_ => True
		},
		|| "A leader is not allowerd to start an election",
	)
	new_term = node.term.increment_by(1)
	node_updated = { ..node, term: new_term, voted_for: Voted(id_self), role: Candidate({ votes_received: Set.single(id_self) }) }
	assert_step({ node_old: node, node_new: node_updated })
	{
		node_updated,
		request: {
			term_candidate: new_term,
			id_candidate: id_self,
			log_entry_last: node.log.last_position(),
		},
	}
}

## Check if we should append new entries
## Returns the index of the leaders previous entry
check_append_new_entries : Log, LogPositionTerm -> Try(LogPosition(LogIndex), [PreviousEntryMismatch])
check_append_new_entries = |log, leader_log_previous_entry| match leader_log_previous_entry {
	Start => Ok(Start)
	Entry({ term, index }) => {
		match log.get(index) {
			Ok(log_entry) => {
				if log_entry.term == term {
					Ok(Entry(index))
				} else {
					Err(PreviousEntryMismatch)
				}
			}
			Err(_) => Err(PreviousEntryMismatch)
		}
	}
}
expect TestUtils.compare(
	check_append_new_entries(Log.([{ term: Term.(1), data: Command([1]) }]), Start),
	Ok(Start),
)
expect TestUtils.compare(check_append_new_entries(Log.([]), Start), Ok(Start))
expect TestUtils.compare(
	check_append_new_entries(
		Log.([{ term: Term.(1), data: Command([1]) }]),
		Entry({ term: Term.(1), index: LogIndex.(0) }),
	),
	Ok(Entry(LogIndex.(0))),
)
expect TestUtils.compare(
	check_append_new_entries(
		Log.([{ term: Term.(1), data: Command([1]) }]),
		Entry({ term: Term.(1), index: LogIndex.(1) }),
	),
	Err(PreviousEntryMismatch),
)
expect TestUtils.compare(
	check_append_new_entries(
		Log.([{ term: Term.(1), data: Command([1]) }]),
		Entry({ term: Term.(2), index: LogIndex.(0) }),
	),
	Err(PreviousEntryMismatch),
)

add_entries : {
	node_log : Log,
	leader_log_previous_entry : LogPosition(LogIndex),
	incoming : List(LogEntry),
} -> Log
add_entries = |{ node_log, leader_log_previous_entry, incoming }| {
	start_index = match leader_log_previous_entry {
		Start => LogIndex.(0)
		Entry(leader_previous_entry) => {
			leader_previous_entry.advance_by(1)
		}
	}
	assert(
		start_index.to_U64() <= node_log.len(),
		|| \\Start index: ${Str.inspect(start_index)} is only allowed to be as high as
			\\ log.len() + 1 , log len: ${Str.inspect(node_log.len())}
	)
	matched = incoming.fold_until(
		0,
		|matched_so_far, entry_new| {
			# we break at the first non matching entry
			match node_log.get(start_index.advance_by(matched_so_far)) {
				Ok(entry_old) => {
					if entry_old.term == entry_new.term {
						Continue(matched_so_far + 1)
					} else {
						Break(matched_so_far)
					}
				}
				Err(_) => Break(matched_so_far)
			}
		},
	)

	if matched == incoming.len() {
		node_log
	} else {
		node_log
			.take_before(start_index.advance_by(matched))
			.append_entries(incoming.drop_first(matched))
	}
}

expect TestUtils.compare(
	add_entries({
		node_log: Log.([{ term: Term.(1), data: Command([2]) }, { term: Term.(1), data: Command([1]) }]),
		leader_log_previous_entry: Start,
		incoming: [{ term: Term.(1), data: Command([2]) }],
	}),
	Log.([{ term: Term.(1), data: Command([2]) }, { term: Term.(1), data: Command([1]) }]),
)
expect TestUtils.compare(
	add_entries({
		node_log: Log.([]),
		leader_log_previous_entry: Start,
		incoming: [{ term: Term.(1), data: Command([2]) }],
	}),
	Log.([{ term: Term.(1), data: Command([2]) }]),
)
expect TestUtils.compare(
	add_entries({
		node_log: Log.([{ term: Term.(1), data: Command([2]) }]),
		leader_log_previous_entry: Entry(LogIndex.(0)),
		incoming: [{ term: Term.(1), data: Command([1]) }],
	}),
	Log.([{ term: Term.(1), data: Command([2]) }, { term: Term.(1), data: Command([1]) }]),
)
expect TestUtils.compare(
	add_entries({
		node_log: Log.([]),
		leader_log_previous_entry: Start,
		incoming: [],
	}),
	Log.([]),
)

## leaders previous entry + the incoming or if the leader has none yet, just the incoming
get_last_new_entry_index : LogPosition(LogIndex), U64 -> LogPosition(LogIndex)
get_last_new_entry_index = |leader_log_previous_entry, log_batch_count| {
	match leader_log_previous_entry {
		Start => {
			if log_batch_count >= 1 {
				Entry(LogIndex.(log_batch_count - 1))
			} else {
				Start
			}
		}
		Entry(previous_entry) => {
			Entry(previous_entry.advance_by(log_batch_count))
		}
	}
}

expect TestUtils.compare(get_last_new_entry_index(Start, 0), Start)
expect TestUtils.compare(get_last_new_entry_index(Start, 2), Entry(LogIndex.(1)))
expect TestUtils.compare(get_last_new_entry_index(Entry(LogIndex.(2)), 0), Entry(LogIndex.(2)))
expect TestUtils.compare(get_last_new_entry_index(Entry(LogIndex.(2)), 2), Entry(LogIndex.(4)))

## Returns the new commit index of the node
advance_commit_index : {
	node_committed_last : LogPosition(LogIndex),
	index_last_new_entry : LogPosition(LogIndex),
	leader_commit_index : LogPosition(LogIndex),
} -> LogPosition(LogIndex)
advance_commit_index = |{ node_committed_last, index_last_new_entry, leader_commit_index }| {
	LogPosition.max(node_committed_last, LogPosition.min(leader_commit_index, index_last_new_entry))
}
expect TestUtils.compare(
	advance_commit_index({
		node_committed_last: Start,
		index_last_new_entry: Entry(LogIndex.(100)),
		leader_commit_index: Start,
	}),
	Start,
)
expect TestUtils.compare(
	advance_commit_index({
		node_committed_last: Entry(LogIndex.(1)),
		index_last_new_entry: Entry(LogIndex.(100)),
		leader_commit_index: Start,
	}),
	Entry(LogIndex.(1)),
)
expect TestUtils.compare(
	advance_commit_index({
		node_committed_last: Entry(LogIndex.(1)),
		index_last_new_entry: Entry(LogIndex.(100)),
		leader_commit_index: Entry(LogIndex.(2)),
	}),
	Entry(LogIndex.(2)),
)
expect TestUtils.compare(
	advance_commit_index({
		node_committed_last: Entry(LogIndex.(1)),
		index_last_new_entry: Entry(LogIndex.(5)),
		leader_commit_index: Entry(LogIndex.(100)),
	}),
	Entry(LogIndex.(5)),
)
expect TestUtils.compare(
	advance_commit_index({
		node_committed_last: Start,
		index_last_new_entry: Entry(LogIndex.(100)),
		leader_commit_index: Entry(LogIndex.(5)),
	}),
	Entry(LogIndex.(5)),
)
expect TestUtils.compare(
	advance_commit_index({
		node_committed_last: Start,
		index_last_new_entry: Entry(LogIndex.(5)),
		leader_commit_index: Entry(LogIndex.(100)),
	}),
	Entry(LogIndex.(5)),
)
expect TestUtils.compare(
	advance_commit_index({
		node_committed_last: Entry(LogIndex.(2)),
		index_last_new_entry: Entry(LogIndex.(0)),
		leader_commit_index: Entry(LogIndex.(5)),
	}),
	Entry(LogIndex.(2)),
)

candidate_log_is_at_least_up_to_date : {
	last_log_entry_follower : LogPositionTerm,
	last_log_entry_candidate : LogPositionTerm,
} -> Bool
candidate_log_is_at_least_up_to_date = |{ last_log_entry_follower, last_log_entry_candidate }| {
	match (last_log_entry_follower, last_log_entry_candidate) {
		(Start, _) => True
		(Entry(_), Start) => False
		(Entry(entry_follower), Entry(entry_candidate)) => {
			match entry_follower.term.order_relative_to(entry_candidate.term) {
				Before => True
				Same => entry_candidate.index >= entry_follower.index
				After => False
			}
		}
	}
}

expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Entry({ term: Term.(1), index: LogIndex.(0) }),
		last_log_entry_candidate: Start,
	}),
	False,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Start,
		last_log_entry_candidate: Start,
	}),
	True,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Start,
		last_log_entry_candidate: Entry({ term: Term.(1), index: LogIndex.(0) }),
	}),
	True,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Entry({ term: Term.(1), index: LogIndex.(1) }),
		last_log_entry_candidate: Entry({ term: Term.(1), index: LogIndex.(1) }),
	}),
	True,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Entry({ term: Term.(1), index: LogIndex.(1) }),
		last_log_entry_candidate: Entry({ term: Term.(1), index: LogIndex.(0) }),
	}),
	False,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Entry({ term: Term.(1), index: LogIndex.(1) }),
		last_log_entry_candidate: Entry({ term: Term.(1), index: LogIndex.(2) }),
	}),
	True,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Entry({ term: Term.(2), index: LogIndex.(0) }),
		last_log_entry_candidate: Entry({ term: Term.(1), index: LogIndex.(0) }),
	}),
	False,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Entry({ term: Term.(2), index: LogIndex.(0) }),
		last_log_entry_candidate: Entry({ term: Term.(1), index: LogIndex.(1) }),
	}),
	False,
)
expect TestUtils.compare(
	candidate_log_is_at_least_up_to_date({
		last_log_entry_follower: Entry({ term: Term.(1), index: LogIndex.(2) }),
		last_log_entry_candidate: Entry({ term: Term.(2), index: LogIndex.(1) }),
	}),
	True,
)
