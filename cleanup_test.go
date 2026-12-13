package tinyvoice

import (
	"context"
	"errors"
	"strings"
	"testing"
)

func TestSafeEdit(t *testing.T) {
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
		if safeEdit(c.a, c.b) != c.ok {
			t.Errorf("%q -> %q", c.a, c.b)
		}
	}
}

func TestCanceledCleanup(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	d := Dictation{Recognizer: transcript("test"), Cleanup: func(context.Context, string) (string, error) {
		cancel()
		return "too late", nil
	}}
	got, err := d.Dictate(ctx, strings.NewReader(""))
	if !errors.Is(err, context.Canceled) || got != (Result{}) {
		t.Errorf("%+v %v", got, err)
	}
}

func TestCleanupWarning(t *testing.T) {
	d := Dictation{Recognizer: transcript("five euros"), Language: "en", Cleanup: LocalCleanup("/nonexistent/tinyvoice")}
	got, err := d.Dictate(context.Background(), strings.NewReader(""))
	var warning *CleanupError
	if !errors.As(err, &warning) || got != (Result{"€5", "€5", true}) {
		t.Errorf("%+v %v", got, err)
	}
}
