import time
import sys

n = 1_000_000
start = time.time()

data = [
	{
	'a': ['abc'],
  },
]

x = None
for i in range(n):
	x = data[0]['a'][0][-1]

print(x)
print(f"\nDone in {time.time()-start}s.")
