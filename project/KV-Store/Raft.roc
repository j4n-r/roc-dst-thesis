import TestUtils

Raft := [].{
	Term := U64.{
		is_eq : _
		is_lt = |Term.(a), Term.(b)| a < b
		is_lte = |Term.(a), Term.(b)| a <= b
		is_gt = |Term.(a), Term.(b)| a > b
		is_gte = |Term.(a), Term.(b)| a >= b
		to_U64 = |Term.(a)| a
		order_relative_to : Term, Term -> [Before, Same, After]
		order_relative_to = |Term.(a), Term.(b)| a.order_relative_to(b)

		expect Term.(1).order_relative_to(Term.(2)) == Before
		expect Term.(1).order_relative_to(Term.(1)) == Same
		expect Term.(2).order_relative_to(Term.(1)) == After

	}

	LogIndex := U64.{
		is_eq : _
		is_lt = |LogIndex.(a), LogIndex.(b)| a < b
		is_lte = |LogIndex.(a), LogIndex.(b)| a <= b
		is_gt = |LogIndex.(a), LogIndex.(b)| a > b
		is_gte = |LogIndex.(a), LogIndex.(b)| a >= b

		to_U64 = |LogIndex.(a)| a

		plus : LogIndex, LogIndex -> LogIndex
		plus = |LogIndex.(a), LogIndex.(offset)| LogIndex.(a + offset)

		min : LogIndex, LogIndex -> LogIndex
		min = |LogIndex.(a), LogIndex.(b)| if (a > b) LogIndex.(b) else LogIndex.(a)
		max : LogIndex, LogIndex -> LogIndex
		max = |LogIndex.(a), LogIndex.(b)| if (a < b) LogIndex.(b) else LogIndex.(a)

	}

	NodeId := U64.{
		is_eq : _
		to_U64 = |NodeId.(a)| a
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
	}
	LogPositionTerm : LogPosition({ term : Term, index : LogIndex })
	Command : [Get, Put, Delete]

	LogEntry : {
		term : Term,
		command : Command,
	}

	Node := {
		# persistent state on all servers
		term : Term,
		voted_for : [NotVoted, Voted(NodeId)],
		log : List(LogEntry),

		# volatile state on all servers
		committed_last : LogPosition(LogIndex), # highest log entry index known to be commited
		applied_last : LogPosition(LogIndex), # highest log entry applied to the state machine

		role : [Follower, Candidate, Leader],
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
				log: [],
				role: Follower,
				voted_for: NotVoted,
			}
		}
	}

	AppendEntriesRequest : {
		term_leader : Term,
		id_leader : NodeId,
		leader_log_previous_entry : LogPositionTerm,
		leader_committed_last : LogPosition(LogIndex),
		log_entries : List(LogEntry),
	}

	AppendEntriesReply : {
		term : Term, # current term of the node for leader to update itself
		log_prev_matched : Bool, # true if follower contained entry matching prev_log_index and prev_log_term
	}

	VoteRequest : {
		term_candidate : Term,
		id_candidate : NodeId,
		log_entry_last : LogPositionTerm,
	}

	VoteReply : {
		term : Term, # for candidate to update itself
		vote_granted : Bool,
	}

	Request : [AppendEntriesRequest(AppendEntriesRequest), VoteRequest(VoteRequest)]

	Reply : [AppendEntriesReply(AppendEntriesReply), VoteReply(VoteReply)]

	get_last_entry : List(LogEntry) -> LogPositionTerm
	get_last_entry = |log| {
		match log.last() {
			Ok(entry) => Entry({ term: entry.term, index: LogIndex.(log.len() - 1) })
			Err(ListWasEmpty) => Start
		}
	}

	## Check if we should append new entries
	## Returns the index of the leaders previous entry
	check_append_new_entries : List(LogEntry), LogPositionTerm -> Try(LogPosition(LogIndex), [PreviousEntryMismatch])
	check_append_new_entries = |log, leader_log_previous_entry| match leader_log_previous_entry {
		Start => Ok(Start)
		Entry({ term, index }) => {
			match log.get(index.to_U64()) {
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
		check_append_new_entries([{ term: Term.(1), command: Put }], Start),
		Ok(Start),
	)
	expect TestUtils.compare(check_append_new_entries([], Start), Ok(Start))
	expect TestUtils.compare(
		check_append_new_entries(
			[{ term: Term.(1), command: Put }],
			Entry({ term: Term.(1), index: LogIndex.(0) }),
		),
		Ok(Entry(LogIndex.(0))),
	)
	expect TestUtils.compare(
		check_append_new_entries(
			[{ term: Term.(1), command: Put }],
			Entry({ term: Term.(1), index: LogIndex.(1) }),
		),
		Err(PreviousEntryMismatch),
	)
	expect TestUtils.compare(
		check_append_new_entries(
			[{ term: Term.(1), command: Put }],
			Entry({ term: Term.(2), index: LogIndex.(0) }),
		),
		Err(PreviousEntryMismatch),
	)

	add_entries : {
		node_log : List(LogEntry),
		leader_log_previous_entry : LogPosition(LogIndex),
		incoming : List(LogEntry),
	} -> List(LogEntry)
	add_entries = |{ node_log, leader_log_previous_entry, incoming }| {
		start_index = match leader_log_previous_entry {
			Start => 0
			Entry(leader_previous_entry) => {
				leader_previous_entry.to_U64() + 1
			}
		}
		matched = incoming.fold_until(
			0,
			|matched_so_far, entry_new| {
				# we break at the first non matching entry
				match node_log.get(start_index + matched_so_far) {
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
				.take_first(start_index + matched)
				.concat(incoming.drop_first(matched))
		}
	}

	expect TestUtils.compare(
		add_entries({
			node_log: [{ term: Term.(1), command: Get }, { term: Term.(1), command: Put }],
			leader_log_previous_entry: Start,
			incoming: [{ term: Term.(1), command: Get }],
		}),
		[{ term: Term.(1), command: Get }, { term: Term.(1), command: Put }],
	)
	expect TestUtils.compare(
		add_entries({
			node_log: [],
			leader_log_previous_entry: Start,
			incoming: [{ term: Term.(1), command: Get }],
		}),
		[{ term: Term.(1), command: Get }],
	)
	expect TestUtils.compare(
		add_entries({
			node_log: [{ term: Term.(1), command: Get }],
			leader_log_previous_entry: Entry(LogIndex.(0)),
			incoming: [{ term: Term.(1), command: Put }],
		}),
		[{ term: Term.(1), command: Get }, { term: Term.(1), command: Put }],
	)
	expect TestUtils.compare(
		add_entries({
			node_log: [],
			leader_log_previous_entry: Start,
			incoming: [],
		}),
		[],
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
				Entry(previous_entry + LogIndex.(log_batch_count))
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
		index_last_new_entry : LogIndex,
		leader_commit_index : LogPosition(LogIndex),
	} -> LogPosition(LogIndex)
	advance_commit_index = |{ node_committed_last, index_last_new_entry, leader_commit_index }| {
		match node_committed_last {
			Entry(node_index) => {
				match leader_commit_index {
					Entry(leader_index) => {
						commit_index = LogIndex.max(
							node_index,
							LogIndex.min(leader_index, index_last_new_entry),
						)
						Entry(commit_index)
					}
					# Note has already committed entries leader not,
					# so the leader commit_index is not bigger then the nodes
					Start => {
						node_committed_last
					}
				}
			}
			Start => {
				match leader_commit_index {
					# Leader index is bigger then the ndoes one
					Entry(leader_index) => {
						commit_index = LogIndex.min(leader_index, index_last_new_entry)
						Entry(commit_index)
					}
					Start => {
						Start
					}
				}
			}
		}
	}

	expect TestUtils.compare(
		advance_commit_index({
			node_committed_last: Start,
			index_last_new_entry: LogIndex.(100),
			leader_commit_index: Start,
		}),
		Start,
	)
	expect TestUtils.compare(
		advance_commit_index({
			node_committed_last: Entry(LogIndex.(1)),
			index_last_new_entry: LogIndex.(100),
			leader_commit_index: Start,
		}),
		Entry(LogIndex.(1)),
	)
	expect TestUtils.compare(
		advance_commit_index({
			node_committed_last: Entry(LogIndex.(1)),
			index_last_new_entry: LogIndex.(100),
			leader_commit_index: Entry(LogIndex.(2)),
		}),
		Entry(LogIndex.(2)),
	)
	expect TestUtils.compare(
		advance_commit_index({
			node_committed_last: Entry(LogIndex.(1)),
			index_last_new_entry: LogIndex.(5),
			leader_commit_index: Entry(LogIndex.(100)),
		}),
		Entry(LogIndex.(5)),
	)
	expect TestUtils.compare(
		advance_commit_index({
			node_committed_last: Start,
			index_last_new_entry: LogIndex.(100),
			leader_commit_index: Entry(LogIndex.(5)),
		}),
		Entry(LogIndex.(5)),
	)
	expect TestUtils.compare(
		advance_commit_index({
			node_committed_last: Start,
			index_last_new_entry: LogIndex.(5),
			leader_commit_index: Entry(LogIndex.(100)),
		}),
		Entry(LogIndex.(5)),
	)
	expect TestUtils.compare(
		advance_commit_index({
			node_committed_last: Entry(LogIndex.(2)),
			index_last_new_entry: LogIndex.(0),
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

	process_request : Node, Request -> (Node, Reply)
	process_request = |node, request| {
		(node_new, reply) = match request {
			AppendEntriesRequest(req) => {
				if req.term_leader < node.term {
					(node, AppendEntriesReply({ term: node.term, log_prev_matched: False }))
				} else {
					# update node term
					node_updated = if (req.term_leader > node.term) { ..node, term: req.term_leader } else node
					# check if and where we have to add entries
					match check_append_new_entries(node_updated.log, req.leader_log_previous_entry) {
						# update/append entries
						Ok(leader_log_previous_entry) => {
							# get the whole new log
							node_log_new = add_entries({
								node_log: node_updated.log,
								leader_log_previous_entry,
								incoming: req.log_entries,
							})
							# get the new commit index
							index_committed_new = match get_last_new_entry_index(
								leader_log_previous_entry,
								req.log_entries.len(),
							) {
								Entry(index_last_new_entry) => {
									advance_commit_index({
										node_committed_last: node.committed_last,
										index_last_new_entry,
										leader_commit_index: req.leader_committed_last,
									})
								}
								Start => node.committed_last
							}
							(
								{
									..node_updated,
									log: node_log_new,
									committed_last: index_committed_new,
								},
								AppendEntriesReply({ term: node_updated.term, log_prev_matched: True }),
							)
						}
						# don't append anything
						Err(PreviousEntryMismatch) => (
							node_updated,
							AppendEntriesReply({ term: node_updated.term, log_prev_matched: False }),
						)
					}
				}
			}
			VoteRequest(req) => {
				if req.term_candidate < node.term {
					(node, VoteReply({ term: node.term, vote_granted: False }))
				} else {
					node_log_last_entry = get_last_entry(node.log)
					candidate_is_up_to_date = candidate_log_is_at_least_up_to_date({
						last_log_entry_follower: node_log_last_entry,
						last_log_entry_candidate: req.log_entry_last,
					})
					(node, VoteReply({ term: node.term, vote_granted: candidate_is_up_to_date }))
				}
			}
		}
		assert_step({ node_old: node, node_new })
		(node_new, reply)
	}
}

assert_step : { node_old : Node, node_new : Node } -> {}
assert_step = |{ node_old, node_new }| {
	debug_str = "\nnode_old: ${Str.inspect(node_old)}\nnode_new: ${Str.inspect(node_new)}\n"

	assert(
		node_old.committed_last.is_at_most_as_high_as(node_new.committed_last),
		"The old node has a higher commit index then the new one${debug_str}",
	)

	last_log_entry = if node_new.log.is_empty() {
		Start
	} else {
		Entry(LogIndex.(node_new.log.len() - 1))
	}
	assert(
		node_new.committed_last.is_at_most_as_high_as(last_log_entry),
		"The committed index is higher then the log length${debug_str}",
	)

	assert(node_old.term <= node_new.term, "Old term is higher then then the new one${debug_str}")

	get_committed_logs = |commit_index, log| match commit_index {
		Start => []
		Entry(index) => {
			log.sublist({ start: 0, len: index.to_U64() + 1 })
		}
	}
	logs_committed_old = get_committed_logs(node_old.committed_last, node_old.log)
	# we use the committed_index of the old node here since it cannot have the newly committed ones
	logs_committed_new = get_committed_logs(node_old.committed_last, node_new.log)
	assert(logs_committed_old == logs_committed_new, "The committed logs changed${debug_str}")
}

assert : Bool, Str -> {}
assert = |ok, message| if (ok) {} else crash message
