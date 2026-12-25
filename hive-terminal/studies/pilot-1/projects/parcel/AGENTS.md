# Rules for this project

- Amounts are whole cents in `int`. Never use `float` for money, not even in between.
- Only the standard library.
- Public functions raise `ValueError` for bad input.
- Tests: `python3 -m unittest discover -s tests`
