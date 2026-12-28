#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"

# the app and the recipe page keep their own copy of the hover and press sizes
app=$(awk '/static let (hovered|pressed): CGFloat/ { print $NF }' Utilities/LeafShape.swift)
hovered=$(echo "$app" | sed -n 1p)
pressed=$(echo "$app" | sed -n 2p)
grep -q ":hover { scale: $hovered; }" Utilities/RecipeMarkdownDocument.swift || { echo "the page grows by another amount than $hovered"; exit 1; }
grep -q "scale: ${pressed#0};" Utilities/RecipeMarkdownDocument.swift || { echo "the page shrinks by another amount than $pressed"; exit 1; }
awk -v up="$hovered" -v down="$pressed" 'BEGIN { exit !(up + down == 2) }' || { echo "growing by $hovered and shrinking by $pressed aren't equal"; exit 1; }
echo "Interaction scale checks passed: $hovered and $pressed"
