// Package tinyvoice transcribes local audio and formats dictated text.
package tinyvoice

import (
	_ "embed"
	"encoding/json"
	"regexp"
	"strings"
	"sync"
	"unicode"
	"unicode/utf8"
)

//go:embed resources/emoji-en.json
var catalogData []byte

type catalog struct {
	SchemaVersion    int
	Language         string
	MaximumNameWords int
	Names            map[string]string
	UnsupportedNames []string
}

var emojiNames = sync.OnceValue(func() map[string]string {
	var c catalog
	if json.Unmarshal(catalogData, &c) != nil || c.SchemaVersion != 1 || c.Language != "en" || c.MaximumNameWords != 5 {
		return nil
	}
	for _, name := range c.UnsupportedNames {
		c.Names[name] = ""
	}
	return c.Names
})

var links = regexp.MustCompile(`(?i)https?://\S+|[\pL\pN_.+\-]+@\S+`)
var ticks = regexp.MustCompile("`+")

// Mask protected bytes so matches can't cross a link or code boundary.
// A shorter run of backticks inside a fenced block is ordinary text.
func mask(s string) string {
	b := []byte(s)
	for _, r := range links.FindAllStringIndex(s, -1) {
		clear(b[r[0]:r[1]])
	}
	start, width := 0, 0
	for _, r := range ticks.FindAllStringIndex(s, -1) {
		if width == 0 {
			start, width = r[0], r[1]-r[0]
		} else if width == r[1]-r[0] {
			clear(b[start:r[1]])
			width = 0
		}
	}
	if width != 0 {
		clear(b[start:])
	}
	return string(b)
}

func word(r rune) bool {
	return unicode.IsLetter(r) || unicode.IsNumber(r) || unicode.IsMark(r) || r == '_'
}

func standalone(s string, start, end int, quantity bool) bool {
	left, _ := utf8.DecodeLastRuneInString(s[:start])
	blocked := `/@#\-`
	if word(left) || strings.ContainsRune(blocked+".", left) || quantity && strings.ContainsRune(",€£$+−", left) {
		return false
	}
	tail := s[end:]
	right, _ := utf8.DecodeRuneInString(tail)
	if word(right) || strings.ContainsRune(blocked, right) {
		return false
	}
	if right == '.' || right == '\'' || right == '’' {
		tail = strings.TrimLeft(tail, ".'’")
		next, _ := utf8.DecodeRuneInString(tail)
		return !word(next)
	}
	return true
}

var words = regexp.MustCompile(`[\pL\pM\pN]+`)

func emojis(s string, final bool, literals map[string]int) string {
	if !strings.Contains(strings.ToLower(s), "emoji") {
		return s
	}
	names := emojiNames()
	spans := words.FindAllStringIndex(mask(s), -1)
	var out strings.Builder
	last := 0
	for i, r := range spans {
		if !strings.EqualFold(s[r[0]:r[1]], "emoji") {
			continue
		}
		name, key, match := "", "", -1
		for j := i - 1; j >= 0 && i-j <= 12; j-- {
			gap := s[spans[j][1]:spans[j+1][0]]
			if strings.Trim(gap, " \t-") != "" {
				break
			}
			name = strings.TrimSpace(strings.ToLower(s[spans[j][0]:spans[j][1]]) + " " + name)
			if _, ok := names[name]; ok {
				match, key = j, name
			}
		}
		if match < 0 {
			continue
		}
		start, end := spans[match][0], r[1]
		symbol := names[key]
		if symbol == "" || start < last || !standalone(s, start, end, false) {
			continue
		}
		if match > 0 {
			prev := spans[match-1]
			if strings.EqualFold(s[prev[0]:prev[1]], "literal") && strings.Trim(s[prev[1]:start], " \t") == "" {
				if !standalone(s, prev[0], end, false) {
					continue
				}
				if literals != nil {
					literals[key]++
				}
				if !final {
					continue
				}
				symbol, start = s[start:end], prev[0]
			}
		}
		out.WriteString(s[last:start])
		out.WriteString(symbol)
		last = end
	}
	if last == 0 {
		return s
	}
	out.WriteString(s[last:])
	return out.String()
}

func eligible(text, language string) bool {
	lang, _, _ := strings.Cut(strings.ReplaceAll(language, "_", "-"), "-")
	return strings.EqualFold(lang, "en") && len(text) <= 65536 && !strings.ContainsRune(text, 0)
}

// Prepare normalizes a transcript while keeping literal escapes for cleanup.
func Prepare(text, language string) string {
	if !eligible(text, language) {
		return text
	}
	return quantities(emojis(text, false, nil))
}

// Finalize consumes literal escapes once. If cleanup dropped an escape,
// fall back to the prepared transcript to preserve the speaker's intent.
func Finalize(prepared, cleaned, language string) string {
	if !eligible(cleaned, language) {
		return cleaned
	}
	if prepared != cleaned && eligible(prepared, language) && strings.Contains(strings.ToLower(prepared), "literal") {
		required, retained := map[string]int{}, map[string]int{}
		emojis(prepared, false, required)
		emojis(cleaned, false, retained)
		for k, n := range required {
			if retained[k] < n {
				cleaned = prepared
				break
			}
		}
	}
	return Normalize(cleaned, language)
}

// Normalize formats a final transcript without an intermediate cleanup step.
func Normalize(text, language string) string {
	if !eligible(text, language) {
		return text
	}
	return quantities(emojis(text, true, nil))
}
