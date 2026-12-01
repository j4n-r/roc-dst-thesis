TestUtils := [].{
	compare = |received, expected| {
		equal = received == expected
		if !equal {
			dbg "expected: ${Str.inspect(expected)}"
			dbg "received: ${Str.inspect(received)}"
		}
		equal
	}

}
