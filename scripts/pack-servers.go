// Generate build-only constants. The key ships with the client, so only use
// credentials intended for public distribution.
package main

import (
	"crypto/aes"
	"crypto/cipher"
	"crypto/rand"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"log"
	"os"
	"path/filepath"
)

func main() {
	if len(os.Args) != 3 {
		log.Fatal("expected destination and bridge directory (or quest)")
	}
	dest, target := os.Args[1], os.Args[2]
	raw := os.Getenv("PUBLIC_SERVERS_JSON")
	if raw == "" {
		raw = "[]"
	}
	if !json.Valid([]byte(raw)) {
		log.Fatal("invalid public server JSON")
	}
	key := make([]byte, 32)
	rand.Read(key)
	block, err := aes.NewCipher(key)
	if err != nil {
		log.Fatal(err)
	}
	gcm, err := cipher.NewGCMWithRandomNonce(block)
	if err != nil {
		log.Fatal(err)
	}
	encode := base64.StdEncoding.EncodeToString
	keyText := encode(key)
	dataText := encode(gcm.Seal(nil, nil, []byte(raw), nil))
	if target == "quest" {
		source := fmt.Sprintf(`package com.cashewteam.goxrealm

internal val SERVER_LIST_KEY = %q
internal val SERVER_LIST_DATA = %q
`, keyText, dataText)
		write(dest, []byte(source))
		return
	}
	// Add a file to the Go package without modifying the server checkout or
	// putting credentials in compiler arguments or the binary's build flags.
	source := fmt.Sprintf(`package main

func init() {
	serverListKey = %q
	serverListData = %q
}
`, keyText, dataText)
	generated := dest + ".go"
	write(generated, []byte(source))
	overlay, err := json.Marshal(map[string]map[string]string{
		"Replace": {filepath.Join(target, "packaged_servers.go"): generated},
	})
	if err != nil {
		log.Fatal(err)
	}
	write(dest, overlay)
}

func write(path string, data []byte) {
	if err := os.WriteFile(path, data, 0600); err != nil {
		log.Fatal(err)
	}
}
