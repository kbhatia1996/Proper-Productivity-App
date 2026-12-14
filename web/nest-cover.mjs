export const maxCoverBytes = 180 * 1024;
const maxInputBytes = 15 * 1024 * 1024;

export function coverLayout(cover) {
  const layout = cover.layout === undefined ? { position_x: 0.5, position_y: 0.5, zoom: 1 } : cover.layout;
  if (!layout || typeof layout !== "object"
      || ![layout.position_x, layout.position_y, layout.zoom].every(Number.isFinite)
      || layout.position_x < 0 || layout.position_x > 1 || layout.position_y < 0 || layout.position_y > 1
      || layout.zoom < 1 || layout.zoom > 4) {
    throw new Error("The cover layout is invalid. Replace the photo or reset its layout.");
  }
  return { position_x: layout.position_x, position_y: layout.position_y, zoom: layout.zoom };
}

export function coverFrame(layout, imageWidth, imageHeight, viewportWidth, viewportHeight) {
  const scale = Math.max(viewportWidth / imageWidth, viewportHeight / imageHeight) * layout.zoom;
  const width = imageWidth * scale;
  const height = imageHeight * scale;
  return { width, height, x: (viewportWidth - width) * layout.position_x, y: (viewportHeight - height) * layout.position_y };
}

export function panCover(layout, deltaX, deltaY, imageWidth, imageHeight, viewportWidth, viewportHeight) {
  const frame = coverFrame(layout, imageWidth, imageHeight, viewportWidth, viewportHeight);
  const clamp = (value) => Math.min(1, Math.max(0, value));
  return {
    ...layout,
    position_x: frame.width > viewportWidth ? clamp(layout.position_x - deltaX / (frame.width - viewportWidth)) : layout.position_x,
    position_y: frame.height > viewportHeight ? clamp(layout.position_y - deltaY / (frame.height - viewportHeight)) : layout.position_y,
  };
}

export function coverImageStyle(layout) {
  const position = `${layout.position_x * 100}% ${layout.position_y * 100}%`;
  return `object-position:${position};transform:scale(${layout.zoom});transform-origin:${position}`;
}

export function coverImageSource(cover) {
  const encoded = cover?.image_base64;
  if (cover?.content_type !== "image/jpeg" || typeof encoded !== "string"
      || encoded.length > maxCoverBytes * 4 / 3 || !/^\/9j\/[A-Za-z0-9+/]*={0,2}$/.test(encoded)) {
    throw new Error("The nest cover is invalid. Replace it with another photo.");
  }
  const data = atob(encoded);
  if (data.length > maxCoverBytes || data.length < 4) {
    throw new Error("The nest cover is invalid. Replace it with another photo.");
  }
  return `data:image/jpeg;base64,${encoded}`;
}

export async function prepareCoverPhoto(file) {
  if (!file || file.size === 0 || !file.type.startsWith("image/")) {
    throw new Error("Choose a photo, such as a JPEG or PNG.");
  }
  if (file.size > maxInputBytes) throw new Error("Choose a photo smaller than 15 MB.");
  const bitmap = await createImageBitmap(file).catch(() => {
    throw new Error("This photo could not be opened. Try a JPEG or PNG.");
  });
  try {
    if (!bitmap.width || !bitmap.height || bitmap.width * bitmap.height > 50_000_000) {
      throw new Error("Choose a photo with no more than 50 megapixels.");
    }
    const canvas = document.createElement("canvas");
    const scale = Math.min(1, 1600 / Math.max(bitmap.width, bitmap.height));
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    const context = canvas.getContext("2d");
    if (!context) throw new Error("Your browser could not prepare the cover photo.");
    context.fillStyle = "#000";
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    for (const quality of [0.85, 0.7, 0.55, 0.4, 0.25]) {
      const source = canvas.toDataURL("image/jpeg", quality);
      const image_base64 = source.split(",")[1];
      if (image_base64 && image_base64.length <= maxCoverBytes * 4 / 3) {
        const cover = { image_base64, content_type: "image/jpeg" };
        coverImageSource(cover);
        return cover;
      }
    }
    throw new Error("This photo is too detailed to fit. Try a simpler photo.");
  } finally {
    bitmap.close();
  }
}
