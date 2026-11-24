app [main!] { pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst" }

import Raft
# import RaftTest

main! = |raw_args| {
	Ok({})
	# args = raw_args.map(Str.inspect)
	#
	# arg_result = args.first()
	# match arg_result {
	# 	Ok(first_argument.is_eq("--test") => {
	# 		echo!("received argument: ${first_argument}\n")
	# 		Ok({})
	# 	}
	# 	Err(_) => {
	#            Ok({})
	# 	}
	# }
}
