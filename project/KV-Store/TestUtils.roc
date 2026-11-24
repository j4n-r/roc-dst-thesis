TestUtils := [].{
	check = |received, expected| {
		equal = received == expected
		if !equal {
			dbg { expected, received }
		}
		equal
	}

}
