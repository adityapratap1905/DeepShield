# DeepShield false-positive investigation

## What was audited

DeepShield has three relevant image paths, and their scores have different meanings:

- `POST /api/v1/scan/image` runs Community Forensics ViT-Small on the whole photo for an AI-generation signal, then runs a separate ONNX face-manipulation model on YuNet face crops. The face path already has a borderline/inconclusive state. Its pretrained model is not the FF++ EfficientNet below.
- `POST /api/v2/detect/image` runs the custom EfficientNet-B0 trained on FaceForensics++ C23. It is a face-manipulation detector, not a general AI-generated-image detector.
- `POST /api/v2/detect/video` samples up to four frames and averages per-frame scores. It is frame aggregation, not a temporal model.

The active custom checkpoint is EfficientNet-B0 (`faceforensicspp-efficientnet_b0-c23-v1`), trained on 20,000 C23 frames from 5,000 source videos. The official train/validation/test source-video splits are disjoint. The training split has 720 real and 2,880 manipulated videos; validation and test each have 140 real and 560 manipulated videos. Training equalizes video/class sampling, but validation and test therefore have 80% manipulated examples. The image threshold `0.1828072` was selected to maximize fake-class F1 on that validation distribution. This operating point calls many real FF++ samples fake.

Training preparation crops the largest detected face with context (or uses a full-frame fallback when no face is found). Before this change, custom image inference averaged up to ten detected faces. The image path therefore differed from training and could give small secondary faces the same weight as the primary face. Video evaluation also uses multi-face averaging, so that behavior is preserved for video.

The separate pretrained face ONNX model was also checked against FF++: at its existing 0.55 operating point, its held-out fake recall is only 2.0% and its false-positive rate is 0.54%. Moving its threshold on this cross-dataset result would not be a reliable fix. The whole-image AI-generation detector has no representative, independently labeled real-world calibration set in this repository, so its decision threshold and weights were left alone.

## Changes

- Custom single-image inference now scores only the largest detected face, matching the training crop selection. No-face fallback remains full-frame. Video continues to average all detected face scores as before.
- Image and video responses add `assessment` with `likely_authentic`, `inconclusive`, or `likely_manipulated`. They retain the existing `prediction`, score, and threshold fields for API compatibility. The new category is an FF++ validation-selected operating band, not a calibrated probability.
- The bands are enabled only when the exact checkpoint, YuNet file, preprocessing settings, and video configuration match `model/config/deepfake_decision_bands.json`. An artifact or setting mismatch returns `assessment: "unavailable"`; the old binary result still works.
- Both photo endpoints add heuristic quality diagnostics for resolution, exposure, and possible blur/low detail. A warning says image quality or lighting may affect reliability. The raw detector scores and legacy predictions remain available, while a quality flag makes both photo assessments inconclusive and excludes the findings from positive-evidence counts. Quality diagnostics do not count as manipulation evidence.
- The FF++ image endpoint now applies that quality gate to its stored finding as well as the response: a flagged sample is recorded as inconclusive, with the raw `FAKE`/`REAL` prediction and score retained only as model output. This prevents a warning result from still increasing positive-signal counts.
- Training augmentation now includes mild gamma/exposure changes, perspective variation, downsample/restore, and low-amplitude sensor noise alongside existing crop, flip, color, rotation, blur, and JPEG transforms. The active weights were not retrained: FF++ alone does not provide the diverse real-world hard negatives needed to validate such a model change.
- The web result view and mobile video result view display the new FF++ category; photo quality warnings also appear in the mobile reasons and web result.

## Evaluation

Image scores were produced from one middle, full-resolution frame per source video using the production YuNet detection, crop, padding, and model preprocessing. This avoids the earlier prepared-image mismatch and prevents repeated frames from overweighting the sample. There are 140 genuine and 560 manipulated test videos. The binary baseline below uses the old saved threshold and largest-face scoring; the earlier all-face production behavior is shown for the same raw frames.

| Image path on the same held-out raw-frame sample | Accuracy | Precision | Recall | F1 | FPR | ROC-AUC | Confusion matrix (real/fake rows, real/fake columns) |
|---|---:|---:|---:|---:|---:|---:|---|
| Existing all-face mean, threshold 0.1828 | 0.8500 | 0.8594 | 0.9714 | 0.9120 | 0.6357 | 0.8854 | `[[51, 89], [16, 544]]` |
| Largest-face path, same threshold | 0.8629 | 0.8730 | 0.9696 | 0.9188 | 0.5643 | 0.9020 | `[[61, 79], [17, 543]]` |

The largest-face path reduced the false-positive rate by 7.1 percentage points on this sample while changing fake recall from 97.1% to 97.0%. It is a modest measured improvement, not a fix for the model's broader dataset bias.

The validation band sets a lower cutoff of `0.2108700` and an upper cutoff of `0.8516200`. On test, the three-way confusion matrix (actual real/fake rows; predicted likely authentic / likely manipulated / inconclusive columns) is:

```text
[[66, 8, 66],
 [19, 339, 202]]
```

This means 8/140 real videos received a definite manipulation assessment (5.7%); 19/560 fake videos fell into likely authentic (3.4%); 268/700 results were inconclusive (38.3%). The definite manipulation category had 97.7% precision and detected 60.5% of manipulated samples. Counting inconclusive results as needing review, 96.6% of manipulated samples were either likely manipulated or inconclusive. Among the 432 non-inconclusive results, accuracy was 93.8%. The inconclusive bucket is material and must stay visible to users.

| Three-way operating point | Definite-manipulation FPR | Fake samples labeled likely authentic | Inconclusive share | Precision of definite manipulation | Definite fake recall |
|---|---:|---:|---:|---:|---:|
| Image, 140 real / 560 fake videos | 5.7% | 3.4% | 38.3% | 97.7% | 60.5% |
| Video, 140 real / 560 fake videos | 4.3% | 4.6% | 30.4% | 98.4% | 68.0% |

These low definite-manipulation FPR values require preserving the inconclusive class. If a downstream caller treats every inconclusive result as an alert, the effective FPR becomes 52.9% for image (74/140 real videos) and 47.1% for video (66/140), so collapsing the categories would erase the benefit. The backward-compatible binary `prediction` fields remain available; clients should read `assessment` to display the new three-way result.

Video thresholds remain unchanged (`mean` aggregation, binary threshold `0.4090859`). The added review band uses validation-only cutoffs `0.3469945` and `0.6889007`. Existing held-out binary results are accuracy 0.8814, precision 0.9119, recall 0.9429, F1 0.9271, FPR 0.3643, ROC-AUC 0.9144, confusion matrix `[[89, 51], [32, 528]]`. The three-way test confusion matrix is:

```text
[[74, 6, 60],
 [26, 381, 153]]
```

The definite manipulation category has 98.4% precision and detects 68.0% of manipulated videos; 4.3% of real videos are in that category, 4.6% of manipulated videos fall into likely authentic, and 30.4% of all videos are inconclusive. Counting inconclusive results as needing review, 95.4% of manipulated test videos are not called likely authentic. The FPR figures use only 140 real test videos, so one video changes FPR by about 0.71 percentage points.

The calibration can be reproduced with `python model/scripts/calibrate_false_positive_review_bands.py` when the local C23 videos, manifests, model artifacts, and saved video evaluation outputs are present. The script selects bands on validation scores and reports test results without using test labels to choose thresholds.

## User-supplied phone-photo replay

Four original JPEGs from the same nighttime gathering were run through both photo routes on 2026-12-04. The user confirmed these are genuine phone-camera photos. They are treated as four hard-negative examples from one correlated scene, not as a representative accuracy set.

| Image | Whole-photo AI-generation score | Mobile face score (max) | New mobile assessment | Faces scored | FF++ face score / assessment |
|---|---:|---:|---:|---:|---|
| `IMG-20261031-WA0043.jpg.jpeg` | 0.000114 (no signal) | 0.772 (raw signal) | Inconclusive | 5 | 0.353 / inconclusive |
| `IMG-20261031-WA0116.jpg.jpeg` | 0.001187 (no signal) | 0.769 (raw signal) | Inconclusive | 7 | 0.476 / inconclusive |
| `IMG-20261031-WA0112.jpg.jpeg` | 0.000588 (no signal) | 0.957 (raw signal) | Inconclusive | 6 | 0.060 / likely authentic |
| `IMG-20261031-WA0122.jpg.jpeg` | 0.001461 (no signal) | 0.655 (raw signal) | Signal | 6 | 0.357 / inconclusive |

With the original maximum-only mobile decision, all four photos received a false manipulation signal against the user's labels. The whole-image Community Forensics detector did not flag any. The added group-photo review rule changes three to inconclusive and leaves one with a signal; that remaining signal is still a false positive for this set. Three of four FF++ binary scores exceed its legacy threshold, but its validation-selected band leaves those three inconclusive and one likely authentic. These results confirm the models behave differently and must not be collapsed into one generic "AI/deepfake" score.

The false positive originates in the pretrained mobile face ONNX path. It scores up to ten detected faces. Previously, its highest individual score determined the photo verdict. Per-face replay gives top-two scores of `0.772/0.467`, `0.769/0.404`, `0.957/0.416`, and `0.655/0.591`. One face dominates in three photos; two faces score above the mobile cutoff in the fourth. This pattern is consistent with a domain-generalization/calibration failure on this nighttime phone-photo scene; it does not prove which visual feature caused the model response. Whole-photo quality checks returned `no_obvious_issue` for all four because their global luminance was 49.76 to 58.80 and global Laplacian variance was 1,127.95 to 2,721.46. One high-scoring face crop in `WA0112` was locally low-detail (Laplacian variance 31.37), showing that global sharpness can hide face-level blur. Other high-scoring face crops were not similarly low-detail, so blur alone does not explain the four errors.

To reduce certainty on an isolated face outlier, mobile photo decisions now require at least two analyzed faces above the existing positive cutoff (`0.55`) before returning a group-photo signal. A multi-face photo with one strong score is inconclusive; its maximum score, raw model prediction, per-face scores, and supporting-face count remain available. Single-face decisions are unchanged. This candidate policy moves three of these four examples from a definite false signal to inconclusive; it does not prove authenticity or improve the ONNX model itself. It has not been measured on a held-out manipulated group-photo set. A real edit affecting only one person in a group may therefore become inconclusive and require review. The mobile ONNX artifact has no compatible training checkpoint here, and these samples all come from one scene. Collect diverse, independently captured genuine photos and representative manipulated group photos, then measure this policy on untouched data before claiming a general accuracy improvement.

## Limits and next data needed

- These results describe FaceForensics++ C23, not arbitrary phone photos or every kind of AI-generated media. The held-out set is video-separated but has a 1:4 genuine/manipulated ratio and only 140 genuine videos.
- The custom image assessment uses one middle frame per video. The production model score is still uncalibrated as a probability. A low score cannot prove authenticity.
- Quality limits are transparent screening heuristics (short side under 256 px, mean luminance outside 40–215, or Laplacian variance under 35 on a bounded preview). They can flag flat or low-detail scenes as well as blur, and they do not guarantee reliability.
- Four user-supplied genuine phone photos from one nighttime gathering were evaluated above. They are too correlated and few to support general lighting, angle, expression, skin-tone, or occlusion performance claims. They were not used to train weights.
- Before deployment, collect consented, source-separated, diverse genuine photos and representative manipulations. Include paired low-light, bright, rotated, compressed, downscaled, and occluded examples; retain difficult genuine false positives for review. Evaluate each source separately, publish per-condition FPR/recall, then consider retraining and recalibrate on a representative validation set.
