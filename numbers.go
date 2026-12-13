package tinyvoice

import (
	"regexp"
	"strconv"
	"strings"
)

// Store millionths to avoid rounding prices or fractional spoken quantities.
const one int64 = 1_000_000

var small = func() map[string]int64 {
	m := map[string]int64{}
	for i, w := range strings.Fields("zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen") {
		m[w] = int64(i)
	}
	for i, w := range strings.Fields("twenty thirty forty fifty sixty seventy eighty ninety") {
		m[w] = int64(i+2) * 10
	}
	return m
}()
var scales = map[string]int64{"thousand": 1000, "million": 1000000, "billion": 1000000000}

func integer(w []string) int64 {
	if len(w) == 0 {
		return -1
	}
	a, ok := small[w[0]]
	if !ok {
		return -1
	}
	if len(w) == 1 {
		return a
	}
	if w[1] == "hundred" && a >= 1 && a <= 9 {
		if len(w) == 2 {
			return a * 100
		}
		rest := w[2:]
		if rest[0] == "and" {
			rest = rest[1:]
		}
		if b := integer(rest); b > 0 && b < 100 {
			return a*100 + b
		}
	}
	if b := small[w[1]]; len(w) == 2 && a >= 20 && b >= 1 && b <= 9 {
		return a + b
	}
	return -1
}

func group(w []string) int64 {
	if len(w) == 0 {
		return -1
	}
	whole, frac := int64(-1), ""
	if len(w) == 1 && w[0][0] >= '0' && w[0][0] <= '9' {
		if len(w[0]) > 18 {
			return -1
		}
		a, b, _ := strings.Cut(strings.ReplaceAll(w[0], ",", ""), ".")
		n, err := strconv.ParseInt(a, 10, 64)
		if err != nil {
			return -1
		}
		whole, frac = n, b
	} else {
		for i, word := range w {
			if word != "point" {
				continue
			}
			if i == len(w)-1 {
				return -1
			}
			for _, d := range w[i+1:] {
				if v, ok := small[d]; ok && v < 10 {
					frac += strconv.FormatInt(v, 10)
				} else if len(d) == 1 && d[0] >= '0' && d[0] <= '9' {
					frac += d
				} else {
					return -1
				}
			}
			w = w[:i]
			break
		}
		whole = integer(w)
	}
	if whole < 0 || whole >= 1_000_000_000_000 || len(frac) > 6 {
		return -1
	}
	fraction, _ := strconv.ParseInt((frac + "000000")[:6], 10, 64)
	return whole*one + fraction
}

var splitNumber = regexp.MustCompile(`[ \t-]+`)

func number(s string) int64 {
	w := splitNumber.Split(s, 17)
	if len(w) > 16 {
		return -1
	}
	total, limit := int64(0), int64(1_000_000_000_000)
	start := 0
	for i, word := range w {
		scale := scales[word]
		if scale == 0 {
			continue
		}
		n := group(w[start:i])
		if scale >= limit || n <= 0 || n >= 1000*one {
			return -1
		}
		total += n * scale
		limit, start = scale, i+1
	}
	if start == len(w) {
		return total
	}
	if start > 0 && w[start] == "and" {
		start++
	}
	tail := group(w[start:])
	if tail < 0 || tail >= limit*one {
		return -1
	}
	return total + tail
}

// Format an integer divided by a power of ten, retaining significant digits.
func decimal(n int64, places int) string {
	s := strconv.FormatInt(n, 10)
	if len(s) <= places {
		s = strings.Repeat("0", places+1-len(s)) + s
	}
	i := len(s) - places
	return strings.TrimRight(strings.TrimRight(s[:i]+"."+s[i:], "0"), ".")
}
