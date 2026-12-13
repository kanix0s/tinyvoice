package tinyvoice

import (
	"fmt"
	"math"
	"regexp"
	"strconv"
	"strings"
)

const digits = `[0-9]+(?:,[0-9]{3})*(?:\.[0-9]+)?`

var basic = func() string {
	names := []string{digits}
	for k := range small {
		names = append(names, k)
	}
	return "(?:" + strings.Join(names, "|") + ")"
}()
var numeric = basic + `|hundred|thousand|million|billion|point`
var phrase = `(` + basic + `(?:[ \t-]+(?:` + numeric + `|and))*)`
var preceding = regexp.MustCompile(`(?i)\b(?:` + numeric + `|minus|negative|plus|trillion|quadrillion|quintillion)[ \t-]+$`)

// Capture the full amount (including minor units) before checking boundaries.
// Otherwise a rejected suffix could still leave a partially rewritten price.
var quantity = regexp.MustCompile(`(?i)` + phrase + `(?:` +
	`[ \t]+(euro cents?|us cents?|pence|penny|euros?|dollars?|british pounds?|pounds? sterling|pounds?)` +
	`(?:[ \t]+and[ \t]+` + phrase + `[ \t]+(cents?|pence|penny))?` +
	`|[ \t]*([bm]?)[ \t]+parameters?` +
	`|[ \t]+(tokens?(?:[ \t]+per[ \t]+second|[ \t]*/[ \t]*(?:second|sec|s))))`)

func quantities(s string) string {
	var out strings.Builder
	last := 0
	for _, r := range quantity.FindAllStringSubmatchIndex(mask(s), -1) {
		start, end := r[0], r[1]
		if !standalone(s, start, end, true) || preceding.MatchString(s[max(0, start-64):start]) {
			continue
		}
		field := func(i int) string {
			a, b := r[2*i], r[2*i+1]
			if a < 0 {
				return ""
			}
			return strings.ToLower(s[a:b])
		}
		raw := field(1)
		n := number(raw)
		if n < 0 {
			continue
		}
		var value string
		switch {
		case field(2) != "":
			value = money(n, field(2), field(3), field(4))
		case field(6) != "":
			value = decimal(n, 6) + " tokens per second"
			if n == one {
				value = "1 token per second"
			}
		default:
			value = parameters(n, raw, field(5))
		}
		if value != "" {
			out.WriteString(s[last:start])
			out.WriteString(value)
			last = end
		}
	}
	if last == 0 {
		return s
	}
	out.WriteString(s[last:])
	return out.String()
}

func parameters(n int64, raw, suffix string) string {
	// Convert millionths into whole parameters before choosing a display unit.
	if suffix != "" {
		for scale := range scales {
			if strings.Contains(raw, scale) {
				return ""
			}
		}
	}
	switch suffix {
	case "b":
		if n > math.MaxInt64/1000 {
			return ""
		}
		n *= 1000
	case "m": // Already in units of one parameter.
	default:
		if n%one != 0 {
			return ""
		}
		n /= one
	}
	switch {
	case n >= 1_000_000_000:
		return decimal(n, 9) + "B parameters"
	case n >= 1_000_000:
		return decimal(n, 6) + "M parameters"
	case n == 1:
		return "1 parameter"
	default:
		return strconv.FormatInt(n, 10) + " parameters"
	}
}

func money(n int64, unit, minor, kind string) string {
	symbol := "£"
	if strings.HasPrefix(unit, "euro") {
		symbol = "€"
	} else if strings.HasPrefix(unit, "dollar") || strings.HasPrefix(unit, "us") {
		symbol = "$"
	}
	if strings.Contains(unit, "cent") || unit == "pence" || unit == "penny" {
		if minor != "" || n%one != 0 || n >= 100*one {
			return ""
		}
		if symbol == "£" {
			return decimal(n, 6) + "p"
		}
		return fmt.Sprintf("%s0.%02d", symbol, n/one)
	}
	if (unit == "pound" || unit == "pounds") && minor == "" {
		return ""
	}
	if minor != "" {
		cents := number(minor)
		if cents < 0 || cents >= 100*one || cents%one != 0 || n%one != 0 || (symbol == "£") != strings.HasPrefix(kind, "pen") {
			return ""
		}
		n += cents / 100
	}
	if n%(one/100) != 0 {
		return ""
	}
	if n%one == 0 && minor == "" {
		return symbol + decimal(n, 6)
	}
	return fmt.Sprintf("%s%d.%02d", symbol, n/one, n%one/(one/100))
}
