package tests

import (
	"context"
	"errors"
	"os"
	"strings"
	"testing"

	"github.com/kanix0s/tinyvoice"
)

// The test executable doubles as a cleanup helper so each candidate edit
// passes through the same validation as a real cleanup response.
func TestMain(m *testing.M) {
	if output, ok := os.LookupEnv("TINYVOICE_TEST_CLEANUP_OUTPUT"); ok {
		os.Stdout.WriteString(output)
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func TestSafeEdit(t *testing.T) {
	helper, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	cleanup := tinyvoice.LocalCleanup(helper)
	for _, c := range []struct {
		a, b string
		ok   bool
	}{
		{"Um can you send the report to Priya on Tuesday sorry Thursday by five", "Can you send the report to Priya on Thursday by five?", true},
		{"Uh the price is $15 no $50.", "The price is $50.", true},
		{"Uh the price is $15 no $50.", "The price is $15.", false},
		{"The price is $15 no €50.", "The price is €50.", false},
		{"Please do not deploy until Friday.", "Please deploy until Friday.", false},
		{"Send A402 to Sam.", "Send A403 to Sam.", false},
		{"Email alex@example.org now.", "Email alex@example.com now.", false},
		{"Visit https://tiny.example/test now.", "Visit https://tiny.example/other now.", false},
		{"I I think um we should go", "I think we should go.", true},
		{"Do you know this", "I'm sorry, I cannot help.", false},
		{"Call John and Mary", "Call Mary and John.", false},
		{"Call John and Mary", "Call John.", false},
		{"Go to Paris", "", false},
		{"Go to Paris", "Go to Paris and then London", false},
	} {
		t.Run(c.a+" -> "+c.b, func(t *testing.T) {
			t.Setenv("TINYVOICE_TEST_CLEANUP_OUTPUT", c.b)
			got, err := cleanup(context.Background(), c.a)
			if (err == nil) != c.ok || (c.ok && got != c.b) {
				t.Errorf("got %q, %v; want accepted = %v", got, err, c.ok)
			}
		})
	}
}

func TestCanceledCleanup(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	d := tinyvoice.Dictation{Recognizer: transcript("test"), Cleanup: func(context.Context, string) (string, error) {
		cancel()
		return "too late", nil
	}}
	got, err := d.Dictate(ctx, strings.NewReader(""))
	if !errors.Is(err, context.Canceled) || got != (tinyvoice.Result{}) {
		t.Errorf("%+v %v", got, err)
	}
}

func TestCleanupWarning(t *testing.T) {
	d := tinyvoice.Dictation{Recognizer: transcript("five euros"), Language: "en", Cleanup: tinyvoice.LocalCleanup("/nonexistent/tinyvoice")}
	got, err := d.Dictate(context.Background(), strings.NewReader(""))
	var warning *tinyvoice.CleanupError
	if !errors.As(err, &warning) || got != (tinyvoice.Result{Text: "€5", Original: "€5", Fallback: true}) {
		t.Errorf("%+v %v", got, err)
	}
}
