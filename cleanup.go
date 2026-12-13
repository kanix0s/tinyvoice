package tinyvoice

import (
	"context"
	"errors"
	"os/exec"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// CleanupError reports a recoverable failure. The result contains the original.
type CleanupError struct{ Err error }

func (e *CleanupError) Error() string { return "cleanup: " + e.Err.Error() }
func (e *CleanupError) Unwrap() error { return e.Err }

// LocalCleanup sends only the prepared transcript to a one-shot local helper.
func LocalCleanup(path string) func(context.Context, string) (string, error) {
	return func(parent context.Context, text string) (string, error) {
		if len(text) > 65536 {
			return "", errors.New("transcript too long")
		}
		ctx, cancel := context.WithTimeout(parent, 3*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, path)
		// Resolve narrow, unambiguous restarts before generation so the model
		// cannot invert the correction. Keep the full input for fallback.
		prompt := repaired(text)
		if leadingFiller.MatchString(prompt) {
			prompt = leadingFiller.ReplaceAllString(prompt, "")
		}
		cmd.Stdin = strings.NewReader(prompt)
		output, err := cmd.Output()
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
		if err != nil {
			return "", err
		}
		cleaned := strings.TrimSpace(string(output))
		if !safeEdit(text, cleaned) {
			return "", errors.New("unreliable edit")
		}
		return cleaned, nil
	}
}

// Accept a correction only when adjacent values of the same kind are
// separated by an explicit repair cue. Otherwise preserve sensitive tokens.
const weekday = `monday|tuesday|wednesday|thursday|friday|saturday|sunday`
const repair = `[, ]+(?:sorry|no|i mean)[, ]+`

var leadingFiller = regexp.MustCompile(`(?i)^(?:(?:umm?|uhh?|erm)[, ]+)+`)
var dayRepair = regexp.MustCompile(`(?i)\b(?:` + weekday + `)` + repair + `(` + weekday + `)\b`)
var moneyRepair = regexp.MustCompile(`(?i)([€£$])\d+(?:\.\d+)?` + repair + `([€£$]\d+(?:\.\d+)?)`)

func repaired(s string) string {
	s = dayRepair.ReplaceAllString(s, "$1")
	return moneyRepair.ReplaceAllStringFunc(s, func(pair string) string {
		m := moneyRepair.FindStringSubmatch(pair)
		if strings.HasPrefix(m[2], m[1]) {
			return m[2]
		}
		return pair
	})
}

var protected = regexp.MustCompile("(?i)" + `https?://[^\s]+|[\w.+-]+@\S+|[€£$+−-]?[\pL\d_]*\d[\pL\d_]*(?:[.:,/-]\d+)*%?|\b(?:` + numeric + `|no|not|never|none|without|cannot|\w+n['’]t|` + weekday + `|today|tomorrow|yesterday)\b` + "|`[^`]*`")
var refusal = regexp.MustCompile(`(?i)^(?:i (?:can['’]t|cannot|am unable|won['’]t)|i['’]m (?:sorry|unable)|sorry[,!]|here(?: is|['’]s) (?:the|your)|output:|as an ai)`)

func tokens(s string) []string {
	parts := protected.FindAllString(strings.ReplaceAll(s, "’", "'"), -1)
	for i, p := range parts {
		p = strings.TrimRight(p, ".,!?")
		if !strings.ContainsAny(p, "@`") && !strings.Contains(p, "://") && !strings.ContainsFunc(p, unicode.IsDigit) {
			p = strings.ToLower(p)
		}
		parts[i] = p
	}
	return parts
}

func safeEdit(raw, clean string) bool {
	if clean == "" || !utf8.ValidString(clean) || strings.ContainsRune(clean, 0) || refusal.MatchString(clean) || len(clean) > len(raw)*2+12 {
		return false
	}
	return faithful(repaired(raw), clean)
}

// Keep the original word order. Permit punctuation, hesitation removal and
// immediate repetitions, but reject missing clauses, new words and answers.
func faithful(raw, clean string) bool {
	if !slices.Equal(tokens(raw), tokens(clean)) {
		return false
	}
	split := func(s string) []string {
		return strings.FieldsFunc(strings.ToLower(s), func(r rune) bool {
			return unicode.IsSpace(r) || unicode.IsPunct(r) && r != '_' && r != '-'
		})
	}
	a, b := split(raw), split(clean)
	if len(b) == 0 {
		return false
	}
	j := 0
	for i, w := range a {
		if j < len(b) && b[j] == w {
			j++
			continue
		}
		if w == "um" || w == "uh" || w == "erm" || w == "umm" || w == "uhh" || i > 0 && a[i-1] == w {
			continue
		}
		return false
	}
	return j == len(b)
}
