app [main!] {
	pf: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
	rand: "https://github.com/kili-ilo/roc-random/releases/download/0.9.3/HoULZB8QzktiNPYSe9myzy9JQzm1nMbjDPVWoA63QpVf.tar.zst",
}
import pf.OsStr
import pf.Stdout
import pf.Stderr
import Kv

# import Raft

main! : List(OsStr) => Try({}, _)
main! = |raw_args| {
	args = raw_args.map(OsStr.display)

	# get the first argument
	arg_result = args.first().map_err(|_| ZeroArgsGiven)

	match arg_result {
		Err(ZeroArgsGiven) => {
			_ = Stdout.line!("Error ZeroArgsGiven:\n\tI expected one argument, but I got none.\n\tRun the app like this: `roc main.roc input.txt`\n")
			Err(Exit(1))
		}
		Ok(first_argument) => {
			_ = Stdout.line!("received argument: ${first_argument}\n")
			match first_argument {
				"server" => {
					# [listenAddress, joinAddr, nodeId]
					match args.sublist({ start: 1, len: 3 }) {
						[address_listen_str, address_join_str, node_id_str] => {
							Kv.server_run!({ address_listen_str, address_join_str, node_id_str })
						}
						_ => Err(Exit(1))
					}
				}
				"client" => Ok({})
				_ => Err(Exit(1))
			}
		}
	}
}
