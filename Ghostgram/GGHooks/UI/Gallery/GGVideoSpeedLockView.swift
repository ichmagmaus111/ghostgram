import UIKit

/// The down arrow stays visible before the stroke. Completing the ring closes the lock.
public final class GGVideoSpeedLockView: UIView {
    private let arrow = UIImageView(image: UIImage(systemName: "arrow.down"))
    private let icon = UIImageView()
    private let ring = CAShapeLayer()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        tintColor = .white
        arrow.contentMode = .scaleAspectFit
        arrow.frame = CGRect(x: 0, y: 6, width: 11, height: 14)
        addSubview(arrow)
        icon.contentMode = .scaleAspectFit
        icon.frame = CGRect(x: 18, y: 5, width: 14, height: 16)
        addSubview(icon)
        let path = UIBezierPath(arcCenter: CGPoint(x: 25, y: 13), radius: 11, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true)
        for arc in [CAShapeLayer(), ring] {
            arc.path = path.cgPath
            arc.fillColor = nil
            arc.lineWidth = 2
            arc.lineCap = .round
            arc.strokeColor = UIColor.white.withAlphaComponent(arc === ring ? 1 : 0.25).cgColor
            layer.addSublayer(arc)
        }
        update(progress: 0)
    }

    required init?(coder: NSCoder) { fatalError() }

    public func update(progress: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeEnd = progress
        let locked = progress >= 1
        arrow.isHidden = locked
        icon.image = UIImage(systemName: locked ? "lock.fill" : "lock.open.fill")
        CATransaction.commit()
    }
}
