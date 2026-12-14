# Long image previews

User requirement: show the top 1:1 square of long/very long images, preserving four/nine-image puzzle compositions. No extra long/wide labels; viewer retains full images.

Implementation choice: classify a known positive image size as long when height>=2*width. Apply per image in grids; a long single image uses square preview at its existing full/compact width. Detail preview retains its narrower180 logical-pixel width but becomes square. Ordinary portraits and unknown dimensions keep prior layout. The viewer receives the unchanged image list and tapped index; image source/network/cache selection is unchanged.

Verification: eight new widget regressions first failed, then passed. Covers2x/3x/30x image heights, four/nine grids with a normal first image, mixed long/normal portraits, compact preference, detail labels and original-viewer navigation. No backend operations.

Final verification: full Flutter3.50.0 suite683 passed, analyze clean, iOS simulator build succeeded.
