#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"

# the app and the recipe page keep their own copy of the press size
pressed=$(awk '/static let pressed: CGFloat/ { print $NF }' Utilities/LeafShape.swift)
grep -q "scale: ${pressed#0};" Utilities/RecipeMarkdownDocument.swift || { echo "the page shrinks by another amount than $pressed"; exit 1; }

# hovering changes a color, and only a graph node grows
if grep -nE ':hover[^{]*\{[^}]*scale:' Utilities/*.swift; then echo "the page grows something on hover"; exit 1; fi
if grep -rn 'hoveredNode:\|InteractionScale.hovered' --include='*.swift' . | grep -v 'LeafShape\|IngredientGraphView'; then echo "something besides a graph node grows on hover"; exit 1; fi
echo "Interaction scale checks passed: $pressed"
