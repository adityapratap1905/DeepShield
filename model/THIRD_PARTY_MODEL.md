# Third-party pretrained models and detector

DeepShield's active whole-image detector is Detectra v3, a ViT-S/16 fine-tune of Community Forensics. The artifact is pinned to [TensorFold/detectra-v1](https://huggingface.co/TensorFold/detectra-v1), revision `2bbc31161daa46932e05ee6f96e7016ee817bbde`.

- License: MIT
- Intended task: whole-image AI-generation screening; it is not an AI-edit localization model
- Input: 384 x 384 RGB; resize shortest edge to 440 with bilinear interpolation, center crop, ImageNet normalization
- Output: sigmoid of one logit; the upstream decision threshold is `0.65`
- Artifact size: 43,684,258 bytes
- Artifact SHA-256: `1414b9aafaa01a644ed706224973f09b53a1388282104409862df9893b1b962b`
- Upstream model card: reports 97.0% balanced accuracy on WildRF-test and 99.4% on its modern-generator evaluation, including generators listed as held out. Those results are upstream claims and have not been independently reproduced here.

The candidate was run on four unique, user-contributed examples (the feedback queue contained two identical copies of one image). On the user's AI-edited group photo, its score was `0.000386`, so it still does not detect that edit. On two user-labeled genuine photos, scores were `0.000435` and `0.611386`; at the upstream `0.65` threshold these are not positive. The previous model gave the second of those genuine photos a `0.840413` score and called it AI-generated. A fourth image was marked unsure and scored `0.089017`. This small, self-reported set supports the candidate as a better observed false-positive tradeoff, but it contains no confirmed full-image AI-generated positive and cannot measure missed generations or establish broad accuracy. The submitted corrections remain pending review.

The older `buildborderless/CommunityForensics-DeepfakeDet-ViT` artifact may remain locally as `model.onnx` for rollback. It is no longer the default or downloaded by the setup script. The active preprocessing and threshold must match Detectra v3. Neither model establishes authenticity, and small or localized AI edits remain outside the active whole-image detector's demonstrated capability.

## Face manipulation classifier

DeepShield downloads `deepfake_hybrid_final.onnx` and its external weights from [Deep_Fake_Hybrid_Model](https://huggingface.co/nihal4/Deep_Fake_Hybrid_Model), pinned at revision `2a766f25def3f394fc6c7a4ebe638ee99b7472ff`.

- Model: EfficientNet-B1 and RegNetY-800MF hybrid, 260 x 260 RGB face crops, ONNX
- License: MIT, as stated by the upstream model card
- Intended task: classify face crops as real or fake; DeepShield presents the output as a face-manipulation signal
- Training data: [identity-isolated deepfake face dataset](https://huggingface.co/datasets/ThinothW/Deepfake-Identity-Isolated-Dataset-PreP), which includes several face-swap methods and synthetic faces
- ONNX graph size: 1,445,658 bytes; SHA-256: `1c0fb3da21885911398ec6c7b6f9d3053a90ce25a2bcd1a8602fa9ed94076693`
- External weights size: 49,185,792 bytes; SHA-256: `a5a9916ef2bc4c49c927592f7add4d328f5a85ce55fc8408f393e25e7f164267`
- Upstream card reports 95.39% accuracy and 0.9903 ROC-AUC on its listed test split. These are upstream results on that dataset, not a guarantee of DeepShield accuracy on user images.

The classifier includes synthetic faces as well as face swaps and was evaluated on a particular dataset. It may miss unfamiliar manipulation methods, low-quality faces, and crops the face detector does not find. Its score is not a calibrated probability of a swap or authenticity.

### DeepShield cross-dataset check

On 2026-12-04, `scripts/calibrate_mobile_face_threshold.py` evaluated the active ONNX model through the same YuNet-plus-face-crop path used by the mobile photo endpoint. It used the local official video-separated FF++ C23 validation split to choose candidate cutoffs and the held-out FF++ test split only to report results. At the current `0.50` threshold with a `0.05` review margin (positive signal cutoff `0.55`), test false-positive rate was 0.54% (3/560 real frames), while fake recall was 2.01% (45/2,239 fake frames). A validation-selected candidate targeting 5% false positives produced 6.07% test false positives and 8.26% fake recall; 1,540/2,799 test frames were borderline under its review band. This cross-dataset performance is too weak to promote a new threshold. The active weights remain unchanged, and scores from other domains still require their own representative validation.

The model repository currently distributes the ONNX graph and external ONNX weights, without a PyTorch training checkpoint. The upstream model card also limits its reported evaluation to its own dataset. The local feedback collection and export flow can build reviewed examples, but a replacement model will need a compatible training implementation, more varied labels, and successful held-out evaluation.

## YuNet face detector

DeepShield uses the `face_detection_yunet_2023mar.onnx` model from [OpenCV Zoo YuNet](https://github.com/opencv/opencv_zoo/tree/47534e27c9851bb1128ccc0102f1145e27f23f98/models/face_detection_yunet), pinned at OpenCV Zoo revision `47534e27c9851bb1128ccc0102f1145e27f23f98`.

- License: MIT, as stated by OpenCV Zoo
- Artifact size: 232,589 bytes
- Artifact SHA-256: `8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4`

`model/scripts/download_pretrained.py` downloads the listed files and checks each size and SHA-256 before accepting it. Model artifacts are excluded from Git.
