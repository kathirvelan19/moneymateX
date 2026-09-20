package com.monematex.backend.controller;

import com.monematex.backend.service.OCRService;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.multipart.MultipartFile;

import java.util.Map;

@RestController
@RequestMapping("/api/v1/ocr")
@CrossOrigin(origins = "*")
public class OCRController {

    private final OCRService ocrService;

    public OCRController(OCRService ocrService) {
        this.ocrService = ocrService;
    }

    /**
     * JSON payload endpoint — accepts base64 data URL ({ "imageDataUrl": "data:image/jpeg;base64,..." })
     */
    @PostMapping(value = "/scan-receipt", consumes = MediaType.APPLICATION_JSON_VALUE)
    public ResponseEntity<?> scanReceiptJson(@RequestBody Map<String, String> body) {
        String imageBase64 = body.get("imageDataUrl");
        if (imageBase64 == null) {
            imageBase64 = body.get("image");
        }
        if (imageBase64 == null || imageBase64.trim().isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("error", "imageDataUrl is required."));
        }

        try {
            Map<String, Object> result = ocrService.scanReceipt(imageBase64);
            return ResponseEntity.ok(result);
        } catch (Exception e) {
            return ResponseEntity.internalServerError().body(Map.of("error", e.getMessage()));
        }
    }

    /**
     * Multipart file upload endpoint — accepts raw file upload (e.g. form field 'file' or 'image')
     */
    @PostMapping(value = "/scan-receipt", consumes = MediaType.MULTIPART_FORM_DATA_VALUE)
    public ResponseEntity<?> scanReceiptMultipart(
            @RequestParam(value = "file", required = false) MultipartFile file,
            @RequestParam(value = "image", required = false) MultipartFile image) {

        MultipartFile upload = (file != null && !file.isEmpty()) ? file : image;
        if (upload == null || upload.isEmpty()) {
            return ResponseEntity.badRequest().body(Map.of("error", "Image file is required (use 'file' or 'image' field)."));
        }

        try {
            Map<String, Object> result = ocrService.scanReceiptBytes(
                    upload.getBytes(),
                    upload.getContentType(),
                    upload.getOriginalFilename()
            );
            return ResponseEntity.ok(result);
        } catch (Exception e) {
            return ResponseEntity.internalServerError().body(Map.of("error", e.getMessage()));
        }
    }
}
