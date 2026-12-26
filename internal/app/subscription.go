package app

import (
	"encoding/json"
	"errors"
	"flag"
	"github.com/NikaSir/vless-gateway/internal/config"
	"io"
	"os"
	"path/filepath"
	"strings"
)

type inputPaths []string

func (p *inputPaths) String() string { return "" }
func (p *inputPaths) Set(v string) error {
	if v == "" || len(*p) >= 20 {
		return errors.New("invalid input count")
	}
	*p = append(*p, v)
	return nil
}

func importSubscription(args []string, out io.Writer, root string) error {
	fs := flag.NewFlagSet("import-list", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	var inputs inputPaths
	fs.Var(&inputs, "input", "")
	dir := fs.String("output-dir", "", "")
	primary := fs.Int("primary", 0, "")
	reserve := fs.Int("reserve", 0, "")
	if fs.Parse(args) != nil || fs.NArg() != 0 || len(inputs) == 0 {
		return errors.New("import-list requires --input")
	}
	var entries []config.SubscriptionEntry
	for i, input := range inputs {
		f, err := os.Open(input)
		if err != nil {
			return errors.New("subscription input unavailable")
		}
		info, err := f.Stat()
		if err != nil || !info.Mode().IsRegular() || info.Mode().Perm()&0077 != 0 {
			f.Close()
			return errors.New("subscription input must be a private regular file")
		}
		data, err := io.ReadAll(io.LimitReader(f, config.MaxSubscriptionBytes+1))
		f.Close()
		if err != nil {
			return errors.New("subscription input read failed")
		}
		parsed, err := config.ParseSubscription(data)
		if err != nil {
			return err
		}
		if len(entries)+len(parsed) > 500 {
			return errors.New("subscription list too large")
		}
		for _, e := range parsed {
			e.Source = i + 1
			e.Index = len(entries) + 1
			entries = append(entries, e)
		}
	}
	if *dir == "" && *primary == 0 && *reserve == 0 {
		// JSON exposes only indices, compatibility and fixed rejection codes; no labels, URLs or keys.
		return json.NewEncoder(out).Encode(entries)
	}
	s, err := config.SelectSubscription(entries, *primary, *reserve)
	if err != nil {
		return err
	}
	if !filepath.IsAbs(*dir) {
		return errors.New("private absolute staging directory required")
	}
	path, err := filepath.EvalSymlinks(*dir)
	if err != nil {
		return errors.New("staging directory unavailable")
	}
	for _, runtime := range []string{DefaultRoot, root} {
		runtime, _ = filepath.Abs(runtime)
		if resolved, err := filepath.EvalSymlinks(runtime); err == nil {
			runtime = resolved
		}
		if path == runtime || strings.HasPrefix(path, runtime+string(filepath.Separator)) {
			return errors.New("live configuration output forbidden")
		}
	}
	info, err := os.Stat(path)
	if err != nil || !info.IsDir() || info.Mode().Perm() != 0700 {
		return errors.New("staging directory must have mode 0700")
	}
	payload, err := json.MarshalIndent(s, "", "  ")
	if err != nil {
		return errors.New("subscription staging failed")
	}
	dst := filepath.Join(path, "secrets.json")
	o, err := os.OpenFile(dst, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
	if err != nil {
		return errors.New("staging file exists or cannot be created")
	}
	ok := false
	defer func() {
		o.Close()
		if !ok {
			os.Remove(dst)
		}
	}()
	if _, err = o.Write(payload); err != nil || o.Sync() != nil {
		return errors.New("subscription staging write failed")
	}
	if err = o.Close(); err != nil {
		return errors.New("subscription staging close failed")
	}
	ok = true
	_, err = io.WriteString(out, "two compatible profiles staged; no live changes\n")
	return err
}
