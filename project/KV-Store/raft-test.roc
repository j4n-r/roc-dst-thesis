app [main!] {
	pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
	rand: "https://github.com/kili-ilo/roc-random/releases/download/0.9.3/HoULZB8QzktiNPYSe9myzy9JQzm1nMbjDPVWoA63QpVf.tar.zst",
}

import Raft exposing [
	AppendEntriesReply,
	AppendEntriesRequest,
	Log,
	LogIndex,
	Node,
	NodeId,
	Reply,
	Request,
	Term,
]
import TestUtils
import pf.Stdout

Case : {
	description : Str,
	node : Node,
	node_expected : Node,
	request : AppendEntriesRequest,
	reply_expected : AppendEntriesReply,
}

Result : {
	case : Case,
	node_matches : Bool,
	node_got : Node,
	reply_matches : Bool,
	reply_got : Reply,
}

node = Node.new()

append_entries_request : AppendEntriesRequest
append_entries_request = {
	term: Term.(1),
	id: NodeId.(1),
	log_previous_entry: Start,
	log_entries: [],
	committed_last: Start,
}

leader_follower = Follower({ leader: Known(NodeId.(1)) })

append_entries_cases : List(Case)
append_entries_cases = [
	{
		description: "Empty Log + LogStart, node has higher term",
		node: {
			..node,
			term: Term.(2),
		},
		node_expected: {
			..node,
			term: Term.(2),
		},
		request: append_entries_request,
		reply_expected: { term: Term.(2), log_prev_matched: False, index_match: Start },
	},
	{
		description: "Empty Log + LogStart, leader has higher term",
		node: node,
		node_expected: { ..node, term: Term.(1), role: leader_follower },
		request: append_entries_request,
		reply_expected: { term: Term.(1), log_prev_matched: True, index_match: Start },
	},
	{
		description: "Reply false if log doesn’t contain an entry at prevLogIndex (§5.3)",
		node: node,
		node_expected: { ..node, term: Term.(1), role: leader_follower },
		request: {
			..append_entries_request,
			term: Term.(1),
			log_previous_entry: Entry({ index: LogIndex.(1), term: Term.(1) }),
		},
		reply_expected: { term: Term.(1), log_prev_matched: False, index_match: Start },
	},
	{
		description: "Log found at prevLogIndex, no new log entries, nothing commited",
		node: { ..node, term: Term.(1), log: Log.([{ term: Term.(1), data: Command([1]) }]) },
		node_expected: { ..node, term: Term.(1), role: leader_follower, log: Log.([{ term: Term.(1), data: Command([1]) }]) },
		request: {
			..append_entries_request,
			term: Term.(1),
			log_previous_entry: Entry({ index: LogIndex.(0), term: Term.(1) }),
		},
		reply_expected: { term: Term.(1), log_prev_matched: True, index_match: Entry(LogIndex.(0)) },
	},
	{
		description: "Log found at prevLogIndex + new log entries",
		node: { ..node, term: Term.(1), log: Log.([{ term: Term.(1), data: Command([1]) }]) },
		node_expected: {
			..node,
			term: Term.(1),
			role: leader_follower,
			committed_last: Entry(LogIndex.(0)),
			log: Log.(
				[
					{ term: Term.(1), data: Command([1]) },
					{ term: Term.(1), data: Command([2]) },
					{ term: Term.(1), data: Command([3]) },
				],
			),
		},
		request: {
			..append_entries_request,
			term: Term.(1),
			committed_last: Entry(LogIndex.(0)),
			log_previous_entry: Entry({ index: LogIndex.(0), term: Term.(1) }),
			log_entries: [{ term: Term.(1), data: Command([2]) }, { term: Term.(1), data: Command([3]) }],
		},
		reply_expected: { term: Term.(1), log_prev_matched: True, index_match: Entry(LogIndex.(2)) },
	},
	{
		description: "Log found at prevLogIndex + new log entries, node has more then which are send",
		node: {
			..node,
			term: Term.(1),
			log: Log.([{ term: Term.(1), data: Command([1]) }, { term: Term.(1), data: Command([2]) }, { term: Term.(1), data: Command([3]) }]),
		},
		node_expected: {
			..node,
			term: Term.(1),
			role: leader_follower,
			committed_last: Start,
			log: Log.([{ term: Term.(1), data: Command([1]) }, { term: Term.(1), data: Command([2]) }, { term: Term.(1), data: Command([3]) }]),
		},
		request: {
			..append_entries_request,
			term: Term.(1),
			log_previous_entry: Entry({ index: LogIndex.(0), term: Term.(1) }),
			log_entries: [{ term: Term.(1), data: Command([2]) }],
		},
		reply_expected: { term: Term.(1), log_prev_matched: True, index_match: Entry(LogIndex.(1)) },
	},
	{
		description: "Log found at prevLogIndex + new log entries + new term",
		node: { ..node, term: Term.(1), log: Log.([{ term: Term.(1), data: Command([1]) }]) },
		node_expected: {
			..node,
			term: Term.(2),
			role: leader_follower,
			committed_last: Entry(LogIndex.(0)),
			log: Log.([{ term: Term.(1), data: Command([1]) }, { term: Term.(2), data: Command([2]) }]),
		},
		request: {
			..append_entries_request,
			term: Term.(2),
			committed_last: Entry(LogIndex.(0)),
			log_previous_entry: Entry({ index: LogIndex.(0), term: Term.(1) }),
			log_entries: [{ term: Term.(2), data: Command([2]) }],
		},
		reply_expected: { term: Term.(2), log_prev_matched: True, index_match: Entry(LogIndex.(1)) },
	},
	{
		description: "Node: Start: Leader: NothingCommitted, AppendEntries: Log has entries",
		node: node,
		node_expected: { ..node, term: Term.(1), role: leader_follower },
		request: {
			..append_entries_request,
			committed_last: Start,
			log_previous_entry: Entry({ index: LogIndex.(0), term: Term.(1) }),
			log_entries: [{ term: Term.(2), data: Command([2]) }],
		},
		reply_expected: { term: Term.(1), log_prev_matched: False, index_match: Start },
	},
	{
		description: "Node: Start: Leader: NothingCommitted, AppendEntries: Log empty",
		node: {
			..node,
			committed_last: Start,
		},
		node_expected: { ..node, role: leader_follower, committed_last: Start },
		request: {
			..append_entries_request,
			term: Term.(0),
			committed_last: Start,
			log_previous_entry: Start,
			log_entries: [],
		},
		reply_expected: { term: Term.(0), log_prev_matched: True, index_match: Start },
	},
	{
		description: "Leader sends duplicate log",
		node: {
			..node,
			term: Term.(1),
			committed_last: Entry(LogIndex.(0)),
			log: Log.([{ term: Term.(1), data: Command([1]) }]),
		},
		node_expected: {
			..node,
			term: Term.(1),
			role: leader_follower,
			committed_last: Entry(LogIndex.(0)),
			log: Log.([{ term: Term.(1), data: Command([1]) }]),
		},
		request: {
			..append_entries_request,
			committed_last: Entry(LogIndex.(0)),
			log_previous_entry: Start,
			log_entries: [{ term: Term.(1), data: Command([1]) }],
		},
		reply_expected: { term: Term.(1), log_prev_matched: True, index_match: Entry(LogIndex.(0)) },
	},
	{
		description: "Leader sends conflicting log entry with LogStart",
		node: {
			..node,
			term: Term.(1),
			committed_last: Start,
			log: Log.([{ term: Term.(1), data: Command([1]) }]),
		},
		node_expected: {
			..node,
			term: Term.(2),
			role: leader_follower,
			committed_last: Start,
			log: Log.([{ term: Term.(2), data: Command([2]) }]),
		},
		request: {
			..append_entries_request,
			term: Term.(2),
			committed_last: Start,
			log_previous_entry: Start,
			log_entries: [{ term: Term.(2), data: Command([2]) }],
		},
		reply_expected: { term: Term.(2), log_prev_matched: True, index_match: Entry(LogIndex.(0)) },
	},
	{
		description: "Duplicate log but but nothing committed",
		node: {
			..node,
			term: Term.(1),
			committed_last: Start,
			log: Log.([{ term: Term.(1), data: Command([1]) }]),
		},
		node_expected: {
			..node,
			term: Term.(1),
			role: leader_follower,
			committed_last: Entry(LogIndex.(0)),
			log: Log.([{ term: Term.(1), data: Command([1]) }]),
		},
		request: {
			..append_entries_request,
			committed_last: Entry(LogIndex.(0)),
			log_previous_entry: Start,
			log_entries: [{ term: Term.(1), data: Command([1]) }],
		},
		reply_expected: { term: Term.(1), log_prev_matched: True, index_match: Entry(LogIndex.(0)) },
	},
]

run_raft_tests : () -> List(Result)
run_raft_tests = || {
	append_entries_cases.map(
		|case| {
			{ node_updated: node_got, reply: reply_got } = Raft.process_request(case.node, AppendEntriesRequest(case.request))
			{
				case,
				node_matches: node_got == case.node_expected,
				node_got,
				reply_matches: match reply_got {
					AppendEntriesReply(reply) => reply == case.reply_expected
					VoteReply(_) => crash "This shouldn't happen"
				},
				reply_got,
			}
		},
	)
}

print_test_results! : Str, List(Result) => Try({}, _)
print_test_results! = |name, results| {
	Stdout.line!("  ${name}")?
	passed = results.keep_if(|result| result.node_matches and result.reply_matches)
	failed = results.keep_if(|result| !(result.node_matches and result.reply_matches))

	if failed.is_empty() {
		for test in passed {
			Stdout.line!("    PASS ${test.case.description}")?
		}
		Stdout.line!("\n    PASSING: ${passed.len().to_str()}, FAILED: 0\n")?
		Ok({})
	} else {
		for test in failed {
			Stdout.line!("    FAILED ${test.case.description}")?
			if !test.node_matches {
				Stdout.line!("\tnode_expected:\t${Str.inspect(test.case.node_expected)}")?
				Stdout.line!("\tnode_got:\t${Str.inspect(test.node_got)}")?
			}
			if !test.reply_matches {
				Stdout.line!("\treply_expected:\t${Str.inspect(test.case.reply_expected)}")?
				Stdout.line!("\treply_got:\t${Str.inspect(test.reply_got)}")?
			}
			Stdout.line!("")?
		}
		Stdout.line!("\n    PASSING: ${passed.len().to_str()}, FAILED: ${failed.len().to_str()}\n")?
		Err(TestFailed)
	}
}

main! = |_args| {
	results = run_raft_tests()
	print_test_results!("AppendEntriesTests", results)
}
