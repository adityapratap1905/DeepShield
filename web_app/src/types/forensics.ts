export type AppView = 'landing' | 'login' | 'signup' | 'dashboard';

export type DashboardTab = 'overview' | 'scanner' | 'fact-check' | 'security' | 'history' | 'benchmarks' | 'api' | 'profile';

export interface UserProfile {
  id: string;
  name: string;
  email: string;
  createdAt?: string;
  bio?: string;
  avatarUrl?: string;
}

export interface PhotoScanSignals {
  aiGeneratedProbability: number;
  faceManipulationProbability: number;
  facesDetected: number;
  facesAnalyzed: number;
  modelVersion: string;
  faceModelVersion: string;
  decisionThreshold: number;
  faceManipulationPrediction: string;
  faceManipulationAssessment?: string;
  aiGenerationAssessment?: string;
}

export interface MediaScanResult {
  caseId: string;
  timestamp: string;
  title: string;
  mediaType: 'image' | 'video';
  prediction: string;
  assessment?: string;
  qualityWarning?: string;
  fakeProbability: number;
  confidence: number;
  threshold: number;
  modelVersion?: string;
  framesAnalyzed?: number;
  noFaceFrames?: number;
  aggregationMethod?: string;
  photoSignals?: PhotoScanSignals;
  analystNotes: string;
}

export interface BackendHealth {
  status: string;
  model_loaded?: boolean;
  model_version?: string | null;
  model_error?: string | null;
  face_model_version?: string | null;
  ffpp_image_model_loaded?: boolean;
  ffpp_video_model_loaded?: boolean;
  ffpp_image_model_version?: string | null;
  ffpp_model_error?: string | null;
}

export interface FactCheckSource {
  publisher: string;
  publisher_site?: string | null;
  url: string;
  title?: string | null;
  rating?: string | null;
  review_date?: string | null;
  language?: string | null;
  matched_claim?: string | null;
  exact_match: boolean;
  match_rationale?: string;
}

export interface FactCheckClaim {
  id: string;
  text: string;
  verdict: string;
  explanation: string;
  sources: FactCheckSource[];
}

export interface FactCheckReport {
  id: string;
  provider: string;
  extraction_method: string;
  extraction_note?: string;
  submitted_text: string;
  verdict: string;
  created_at?: string | null;
  claims: FactCheckClaim[];
}

export interface UrlSecurityReport {
  id: string;
  provider: string;
  verdict: 'listed_threat' | 'no_list_match';
  target_host: string;
  threat_types: string[];
  match_expires_at?: string | null;
  explanation: string;
}
