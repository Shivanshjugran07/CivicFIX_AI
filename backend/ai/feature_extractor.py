import math
from typing import List, Dict, Any, Optional
from pydantic import BaseModel, Field

from ai.candidate1_adapter import DetectionItem, Candidate1DetectionResponse


class SeverityFeatureVector(BaseModel):
    """
    Interpretable, numeric feature vector extracted from Candidate 1 YOLOv8n
    detections and report metadata for severity modeling.
    """
    detection_count: int = Field(..., description="Total number of detected objects")
    max_confidence: float = Field(..., description="Highest detection confidence (0.0 - 1.0)")
    mean_confidence: float = Field(..., description="Mean detection confidence across all detections")
    confidence_std: float = Field(..., description="Standard deviation of detection confidences")
    total_bbox_area_ratio: float = Field(..., description="Sum of bounding box areas relative to image area")
    max_bbox_area_ratio: float = Field(..., description="Largest bounding box area relative to image area")
    mean_bbox_area_ratio: float = Field(..., description="Mean bounding box area relative to image area")
    affected_area_ratio: float = Field(..., description="Combined footprint bounding area relative to image area")
    normalized_defect_count: float = Field(..., description="Defect count capped at 5 and normalized (0.0 - 1.0)")
    spatial_spread: float = Field(..., description="Normalized Euclidean distance between furthest box centroids")
    largest_to_total_area_ratio: float = Field(..., description="Ratio of largest box area to total detected area")
    image_width: int = Field(..., description="Original image width in pixels")
    image_height: int = Field(..., description="Original image height in pixels")
    has_pothole: int = Field(0, description="Binary flag: pothole detected")
    has_road_crack: int = Field(0, description="Binary flag: road crack detected")
    has_garbage_waste: int = Field(0, description="Binary flag: garbage waste detected")
    has_street_light: int = Field(0, description="Binary flag: street light detected")
    has_water_leak: int = Field(0, description="Binary flag: water leak detected")
    has_waterlog: int = Field(0, description="Binary flag: waterlog detected")
    has_traffic_light: int = Field(0, description="Binary flag: traffic light detected")
    road_proximity_meters: float = Field(10.0, description="Distance from GPS to nearest mapped road center line")
    corroboration_count: int = Field(0, description="Number of independent citizen corroborations")

    def to_feature_list(self) -> List[float]:
        """Convert feature vector to ordered numerical list for model evaluation."""
        return [
            float(self.detection_count),
            self.max_confidence,
            self.mean_confidence,
            self.confidence_std,
            self.total_bbox_area_ratio,
            self.max_bbox_area_ratio,
            self.mean_bbox_area_ratio,
            self.affected_area_ratio,
            self.normalized_defect_count,
            self.spatial_spread,
            self.largest_to_total_area_ratio,
            float(self.image_width),
            float(self.image_height),
            float(self.has_pothole),
            float(self.has_road_crack),
            float(self.has_garbage_waste),
            float(self.has_street_light),
            float(self.has_water_leak),
            float(self.has_waterlog),
            float(self.has_traffic_light),
            self.road_proximity_meters,
            float(self.corroboration_count),
        ]


def extract_severity_features(
    detections: List[DetectionItem],
    image_width: int,
    image_height: int,
    road_proximity_meters: float = 10.0,
    corroboration_count: int = 0,
) -> SeverityFeatureVector:
    """
    Extracts numerical, interpretable features from Candidate 1 YOLO detections.
    Guarantees zero division errors, zero NaN/Inf, and strict bounding.
    """
    w = max(1, image_width)
    h = max(1, image_height)
    image_area = float(w * h)
    diag = math.sqrt(float(w * w + h * h))

    n = len(detections)

    if n == 0:
        return SeverityFeatureVector(
            detection_count=0,
            max_confidence=0.0,
            mean_confidence=0.0,
            confidence_std=0.0,
            total_bbox_area_ratio=0.0,
            max_bbox_area_ratio=0.0,
            mean_bbox_area_ratio=0.0,
            affected_area_ratio=0.0,
            normalized_defect_count=0.0,
            spatial_spread=0.0,
            largest_to_total_area_ratio=0.0,
            image_width=w,
            image_height=h,
            has_pothole=0,
            has_road_crack=0,
            has_garbage_waste=0,
            has_street_light=0,
            has_water_leak=0,
            has_waterlog=0,
            has_traffic_light=0,
            road_proximity_meters=round(road_proximity_meters, 1),
            corroboration_count=corroboration_count,
        )

    confs = [float(d.confidence) for d in detections]
    max_conf = max(confs)
    mean_conf = sum(confs) / n
    conf_std = (
        math.sqrt(sum((c - mean_conf) ** 2 for c in confs) / n) if n > 1 else 0.0
    )

    areas = []
    centroids = []
    min_x, min_y, max_x, max_y = float("inf"), float("inf"), float("-inf"), float("-inf")

    class_flags = {
        0: 0,  # pothole
        1: 0,  # road_crack
        2: 0,  # garbage_waste
        3: 0,  # street_light
        4: 0,  # water_leak
        5: 0,  # waterlog
        6: 0,  # traffic_light
    }

    for d in detections:
        x1, y1, x2, y2 = d.bbox_xyxy
        bw = max(0.0, x2 - x1)
        bh = max(0.0, y2 - y1)
        box_area = bw * bh
        areas.append(box_area)

        cx = (x1 + x2) / 2.0
        cy = (y1 + y2) / 2.0
        centroids.append((cx, cy))

        min_x = min(min_x, x1)
        min_y = min(min_y, y1)
        max_x = max(max_x, x2)
        max_y = max(max_y, y2)

        if d.class_id in class_flags:
            class_flags[d.class_id] = 1

    total_area = sum(areas)
    total_area_ratio = min(1.0, total_area / image_area)
    max_area_ratio = min(1.0, max(areas) / image_area)
    mean_area_ratio = min(1.0, (total_area / n) / image_area)

    # Combined bounding box envelope
    env_w = max(0.0, max_x - min_x)
    env_h = max(0.0, max_y - min_y)
    affected_area_ratio = min(1.0, (env_w * env_h) / image_area)

    normalized_count = min(1.0, float(n) / 5.0)

    # Spatial spread: maximum pairwise distance between centroids normalized by diagonal
    if n > 1:
        max_dist = 0.0
        for i in range(n):
            for j in range(i + 1, n):
                dx = centroids[i][0] - centroids[j][0]
                dy = centroids[i][1] - centroids[j][1]
                dist = math.sqrt(dx * dx + dy * dy)
                if dist > max_dist:
                    max_dist = dist
        spatial_spread = min(1.0, max_dist / diag) if diag > 0 else 0.0
    else:
        spatial_spread = 0.0

    largest_to_total = (max(areas) / total_area) if total_area > 0 else 0.0

    return SeverityFeatureVector(
        detection_count=n,
        max_confidence=round(max_conf, 4),
        mean_confidence=round(mean_conf, 4),
        confidence_std=round(conf_std, 4),
        total_bbox_area_ratio=round(total_area_ratio, 4),
        max_bbox_area_ratio=round(max_area_ratio, 4),
        mean_bbox_area_ratio=round(mean_area_ratio, 4),
        affected_area_ratio=round(affected_area_ratio, 4),
        normalized_defect_count=round(normalized_count, 4),
        spatial_spread=round(spatial_spread, 4),
        largest_to_total_area_ratio=round(largest_to_total, 4),
        image_width=w,
        image_height=h,
        has_pothole=class_flags[0],
        has_road_crack=class_flags[1],
        has_garbage_waste=class_flags[2],
        has_street_light=class_flags[3],
        has_water_leak=class_flags[4],
        has_waterlog=class_flags[5],
        has_traffic_light=class_flags[6],
        road_proximity_meters=round(road_proximity_meters, 1),
        corroboration_count=corroboration_count,
    )
