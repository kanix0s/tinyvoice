package tests

import (
	"encoding/json"
	"os"
	"strings"
	"testing"

	"github.com/kanix0s/tinyvoice"
)

func TestNormalizationContract(t *testing.T) {
	data, err := os.ReadFile("testdata/normalization.json")
	if err != nil {
		t.Fatal(err)
	}
	var fixtures struct {
		SchemaVersion int
		Cases         []struct {
			Input, Expected, Phase, LanguageCode string
			PreparedText                         *string
			Repeatable                           *bool
		}
	}
	if err := json.Unmarshal(data, &fixtures); err != nil || fixtures.SchemaVersion != 1 || len(fixtures.Cases) == 0 {
		t.Fatal("invalid fixtures", err)
	}
	for _, c := range fixtures.Cases {
		lang := c.LanguageCode
		if lang == "" {
			lang = "en"
		}
		format := tinyvoice.Normalize
		if c.Phase == "beforeCleanup" {
			format = tinyvoice.Prepare
		}
		got := format(c.Input, lang)
		if c.PreparedText != nil {
			got = tinyvoice.Finalize(*c.PreparedText, c.Input, lang)
		}
		if got != c.Expected {
			t.Errorf("%q -> %q, want %q", c.Input, got, c.Expected)
		}
		if (c.Repeatable == nil || *c.Repeatable) && format(got, lang) != got {
			t.Errorf("not repeatable: %q", got)
		}
	}
}
func TestCatalog(t *testing.T) {
	data, err := os.ReadFile("../resources/emoji-en.json")
	if err != nil {
		t.Fatal(err)
	}
	var c struct {
		Names            map[string]string
		UnsupportedNames []string
	}
	if err := json.Unmarshal(data, &c); err != nil || len(c.Names) == 0 {
		t.Fatal("invalid catalog", err)
	}
	for name, want := range c.Names {
		if got := tinyvoice.Normalize(name+" emoji", "en"); got != want {
			t.Errorf("%q -> %q, want %q", name, got, want)
		}
	}
	for _, name := range c.UnsupportedNames {
		s := name + " emoji"
		if tinyvoice.Normalize(s, "en") != s {
			t.Error(name)
		}
	}
}
func TestLimits(t *testing.T) {
	for _, s := range []string{"five euros\x00fire emoji", strings.Repeat("five euros ", 7000)} {
		if tinyvoice.Normalize(s, "en") != s {
			t.Error("changed protected input")
		}
	}
}

func TestFractionalParameters(t *testing.T) {
	for input, want := range map[string]string{"0.5b parameters": "500M parameters", "0.001m parameters": "1000 parameters", "1.5 parameters": "1.5 parameters"} {
		if got := tinyvoice.Normalize(input, "en"); got != want {
			t.Errorf("%q -> %q, want %q", input, got, want)
		}
	}
}
