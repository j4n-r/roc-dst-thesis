import TestUtils

Raft := [].{
	Term := U64.{
		is_eq : _
		is_lt = |Term.(a), Term.(b)| a < b
		is_gt = |Term.(a), Term.(b)| a > b
		to_U64 = |Term.(a)| a
	}

	LogIndex := U64.{
		is_eq : _
		is_lt = |LogIndex.(a), LogIndex.(b)| a < b
		is_gt = |LogIndex.(a), LogIndex.(b)| a > b

		to_U64 = |LogIndex.(a)| a

		plus : LogIndex, LogIndex -> LogIndex
		plus = |LogIndex.(a), LogIndex.(offset)| LogIndex.(a + offset)
		minus : LogIndex, LogIndex -> LogIndex
		minus = |LogIndex.(a), LogIndex.(offset)| LogIndex.(a - offset)

		min : LogIndex, LogIndex -> LogIndex
		min = |LogIndex.(a), LogIndex.(b)| if (a > b) LogIndex.(b) else LogIndex.(a)
		max : LogIndex, LogIndex -> LogIndex
		max = |LogIndex.(a), LogIndex.(b)| if (a < b) LogIndex.(b) else LogIndex.(a)
	}

	NodeId := U64.{
		is_eq : _
		to_U64 = |NodeId.(a)| a
	}

	CommitIndex : [NothingCommitted, Committed(LogIndex)]
	Node := {
		# persistent state on all servers
		term_current : Term,
		voted_for ?: NodeId,
		# TODO: Rework this invariant
		# Log : [LogStart, List(LogEntry)]
		log : List(LogEntry),

		# volatile state on all servers
		committed_index : CommitIndex, # highest log entry index known to be commited
		applied_last : LogIndex, # highest log entry applied to the state machine

		# volatile state on leaders (reinitialized after election)
		index_next ?: List(LogIndex), # index of the next log entry to send to each server (init at 0)
		index_match ?: List(LogIndex), # index of the highest log entry know to be replicated on each server (init at 0)

	}.{
		is_eq : _

		new : () -> Node
		new = || {
			{ term_current: Term.(0), committed_index: NothingCommitted, applied_last: LogIndex.(0), log: [] }
		}
	}

	Command : [Get, Put, Delete]

	LogEntry : {
		term : Term,
		command : Command,
	}

	# log entry immediately preceeding new ones
	LogRequestPreviousEntry : [LogStart, PreviousEntry({ index : LogIndex, term : Term })]

	AppendEntriesRequest : {
		term_leader : Term,
		id_leader : NodeId,
		log_previous_entry : LogRequestPreviousEntry,
		log_entries : List(LogEntry),
		index_committed_leader : CommitIndex,
	}

	AppendEntriesReply : {
		term_current : Term, # current_term, for leader to update itself
		log_prev_matched : Bool, # true if follower contained entry matching prev_log_index and prev_log_term
	}

	VoteRequest : {
		term_candidate : Term,
		id_candidate : NodeId,
		log_index_last : LogIndex,
		log_term_last : Term,
	}

	VoteReply : {
		term_current : Term, # for candidate to update itself
		vote_granted : Bool,
	}

	Request : [AppendEntriesRequest(AppendEntriesRequest), VoteRequest(VoteRequest)]

	Reply : [AppendEntriesReply(AppendEntriesReply), VoteReply(VoteReply)]

	## Check if we should append new entries
	## Returns: log_previous_entry
	check_append_new_entries : List(LogEntry), LogRequestPreviousEntry -> Try(LogIndex, [PreviousEntryMismatch])
	check_append_new_entries = |log, log_previous_entry| match log_previous_entry {
		# NOTE: maybe introduce smth like LogStart also for this?
		# But I think it adds an unecessary match but idk
		LogStart => if log.len() == 0 {
			Ok(LogIndex.(0))
		} else {
			Err(PreviousEntryMismatch)
		}
		PreviousEntry(request_previous_entry) => {
			match log.get(request_previous_entry.index.to_U64()) {
				Ok(log_entry) => {
					if log_entry.term == request_previous_entry.term {
						Ok(request_previous_entry.index + LogIndex.(1)) # advance one to get the position of where the entries should start
					} else {
						Err(PreviousEntryMismatch)
					}
				}
				Err(_) => Err(PreviousEntryMismatch) # if the log is empty wait until the leader sends LogStart
			}
		}
	}

	add_entries : List(LogEntry), LogIndex, List(LogEntry) -> List(LogEntry)
	add_entries = |node_log, prev_log_entry, incoming| {
		start = prev_log_entry.to_U64()

		# check up until when the log matches after the log_previous_index
		matched = incoming.fold_until(
			0,
			|matched_so_far, entry_new| {
				# we break at the first non matching entry
				match node_log.get(start + matched_so_far) {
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
			node_log.take_first(start + matched).concat(incoming.drop_first(matched))
		}
	}

	# TODO: fix this be sure to get the invariants right
	# what cant actually happen and what is impossible/ not allowed
	advance_commit_index : Node, U64, CommitIndex, LogIndex -> CommitIndex
	advance_commit_index = |node, log_batch_count, leader_commit_index, leader_prev_log_index| {
		match node.committed_index {
			Committed(node_index) => {
				match leader_commit_index {
					Committed(leader_index) => {
						if leader_index > node_index {
							leader_max_index = LogIndex.min(leader_index, leader_prev_log_index + LogIndex.(log_batch_count))
							# the leader index only if the nodes one is smaller
							commit_index = LogIndex.max(node_index, leader_max_index)
							assert(commit_index.to_U64() <= node.log.len(), "commit index is higher then the log len")
							assert(commit_index.to_U64() <= leader_index.to_U64(), "commit index is higher then the leaders")
							Committed(commit_index)
						} else {
							node.committed_index
						}
					}
					# Note has already committed stuff leader not, so the leader commit_index is not bigger then the nodes
					NothingCommitted => {
						node.committed_index
					}
				}
			}
			NothingCommitted => {
				match leader_commit_index {
					# Leader index is bigger then the ndoes one
					Committed(leader_index) => {
						commit_index = LogIndex.min(leader_index, leader_prev_log_index)
						assert(commit_index.to_U64() <= node.log.len(), "commit index is higher then the log len")
						Committed(commit_index)
					}
					NothingCommitted => {
						NothingCommitted
					}
				}
			}
		}
	}

	process_request : Node, Request -> (Node, Reply)
	process_request = |node, request| {
		match request {
			AppendEntriesRequest(req) => {
				if req.term_leader < node.term_current {
					(node, AppendEntriesReply({ term_current: node.term_current, log_prev_matched: False }))
				} else {
					# update node term
					node_updated = if (req.term_leader > node.term_current) { ..node, term_current: req.term_leader } else node
					match check_append_new_entries(node_updated.log, req.log_previous_entry) {
						# update/append entries
						Ok(request_previous_log_index) => {
							node_log_new = add_entries(node_updated.log, request_previous_log_index, req.log_entries)
							committed_index_new = advance_commit_index(
								node,
								req.log_entries.len(),
								req.index_committed_leader,
								request_previous_log_index,
							)
							(
								{ ..node_updated, log: node_log_new, committed_index: committed_index_new },
								AppendEntriesReply({ term_current: node_updated.term_current, log_prev_matched: True }),
							)
						}
						Err(PreviousEntryMismatch) => (
							node_updated,
							AppendEntriesReply({ term_current: node_updated.term_current, log_prev_matched: False }),
						)
					}
				}
			}
			VoteRequest(_req) => (node, VoteReply({ term_current: node.term_current, vote_granted: False }))
		}
	}
}

assert : Bool, Str -> {}
assert = |ok, message| if (ok) {} else crash message
